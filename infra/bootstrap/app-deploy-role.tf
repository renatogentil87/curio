# app-deploy-role.tf - the role the app pipeline's ECS deploy actions assume in
# the dev account (Deploy-Dev stage in infra/cicd/app-pipeline.tf).
#
# Hand-applied with the rest of bootstrap, never by a pipeline. The app pipeline
# can deploy images with this role but cannot change its own permissions.
#
# Trust: the central account, narrowed to the app pipeline's role with
# aws:PrincipalArn. That form works even before the pipeline role exists.
#
# Permissions: the minimum the CodePipeline ECS standard deploy action needs
# (CodePipeline user guide, "Amazon ECS deploy action reference"), scoped to
# the two dev services, plus reading and decrypting the pipeline artifacts.
#
# Stage and prod get the same role once their ECS services exist.

locals {
  app_pipeline_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/curio-app-codepipeline"
  app_artifact_bucket   = "shopflow-cicd-artifacts-${data.aws_caller_identity.current.account_id}-app"
  dev_account           = var.account_ids["dev"]
}

data "aws_iam_policy_document" "app_deploy_trust" {
  statement {
    sid     = "AppPipeline"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = [local.app_pipeline_role_arn]
    }
  }
}

data "aws_iam_policy_document" "app_deploy_dev_perms" {
  # These two don't support resource-level permissions.
  statement {
    sid       = "TaskDefinitions"
    actions   = ["ecs:DescribeTaskDefinition", "ecs:RegisterTaskDefinition"]
    resources = ["*"]
  }

  statement {
    sid     = "UpdateTheTwoServices"
    actions = ["ecs:DescribeServices", "ecs:UpdateService"]
    resources = [
      "arn:aws:ecs:${var.region}:${local.dev_account}:service/dev-curio/dev-curio-web",
      "arn:aws:ecs:${var.region}:${local.dev_account}:service/dev-curio/dev-curio-api",
    ]
  }

  # Needed when ECS tagging authorization is on: tag the new revision as it's created.
  statement {
    sid     = "TagNewRevisions"
    actions = ["ecs:TagResource"]
    resources = [
      "arn:aws:ecs:${var.region}:${local.dev_account}:task-definition/dev-curio-web:*",
      "arn:aws:ecs:${var.region}:${local.dev_account}:task-definition/dev-curio-api:*",
    ]
    condition {
      test     = "StringEquals"
      variable = "ecs:CreateAction"
      values   = ["RegisterTaskDefinition"]
    }
  }

  # The new revision keeps the same task and execution roles, so it must be
  # allowed to pass exactly those four roles, and only to ECS.
  statement {
    sid     = "PassTheTaskRoles"
    actions = ["iam:PassRole"]
    resources = [
      "arn:aws:iam::${local.dev_account}:role/dev-curio-web-task",
      "arn:aws:iam::${local.dev_account}:role/dev-curio-web-execution",
      "arn:aws:iam::${local.dev_account}:role/dev-curio-api-task",
      "arn:aws:iam::${local.dev_account}:role/dev-curio-api-execution",
    ]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs.amazonaws.com", "ecs-tasks.amazonaws.com"]
    }
  }

  # Read the imagedefinitions files from the app pipeline's artifact bucket
  # (central account). The bucket policy and KMS key policy allow this side.
  statement {
    sid       = "ReadArtifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion"]
    resources = ["arn:aws:s3:::${local.app_artifact_bucket}/*"]
  }
  statement {
    # Any key in the central account, but only the curio-app-artifacts key's
    # policy allows this role, so in practice it can decrypt that key only.
    sid       = "DecryptArtifacts"
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = ["arn:aws:kms:${var.region}:${data.aws_caller_identity.current.account_id}:key/*"]
  }
}

resource "aws_iam_role" "app_deploy_dev" {
  provider           = aws.dev
  name               = "curio-app-deploy"
  assume_role_policy = data.aws_iam_policy_document.app_deploy_trust.json
  tags = {
    Application = "curio"
    ManagedBy   = "terraform"
    Owner       = "platform"
  }
}

resource "aws_iam_role_policy" "app_deploy_dev" {
  provider = aws.dev
  name     = "curio-app-deploy-perms"
  role     = aws_iam_role.app_deploy_dev.id
  policy   = data.aws_iam_policy_document.app_deploy_dev_perms.json
}
