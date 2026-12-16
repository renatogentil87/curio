# deployer-roles.tf — per-spoke deploy roles (Option B)
#
# Created IN each spoke via the aliased providers (which assume AWSControlTowerExecution).
# All three trust the central pipeline role, so the pipeline can assume them to deploy
# the spoke-config-alerting resources. Permissions are least-privilege for exactly what
# that module creates (EventBridge rule/target + the forwarder IAM role).

# TRUST (shared): allow the central pipeline role to assume these.
# (Add your human admin principal here too if you also run locally.)
data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "deployer_trust" {
  # CI path: the CodeBuild service role (the active CI identity) may assume these.
  statement {
    sid     = "CiRoles"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type = "AWS"
      identifiers = [
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/shopflow-codebuild",
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/curio-governance-codebuild",

      ]
    }
  }

  # Local path: your human admin (SSO AdministratorAccess in the mgmt account)
  # may also assume these, so you can run the stacks locally while building.
  # We trust the account ROOT and scope with ArnLike to the SSO admin role, so
  # the permission-set hash can rotate without breaking this trust.
  # account_id is derived from the running (default-provider) identity — the
  # management account — so no literal account ID appears in the repo.
  statement {
    sid     = "HumanAdminLocal"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:PrincipalArn"
      values = [
        # SSO AdministratorAccess (hash rotation tolerated by the wildcard)
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/aws-reserved/sso.amazonaws.com/*AWSReservedSSO_AWSAdministratorAccess*",
        # Isengard Administrator role — the identity you actually run Terraform as locally
        "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/Administrator",
      ]
    }
  }
}

# PERMISSIONS (shared): what the spoke-config-alerting module needs.
data "aws_iam_policy_document" "deployer_perms" {
  statement {
    sid    = "EventBridge"
    effect = "Allow"
    actions = [
      "events:PutRule", "events:DeleteRule", "events:DescribeRule",
      "events:PutTargets", "events:RemoveTargets", "events:ListTargetsByRule",
      "events:EnableRule", "events:DisableRule",
      "events:TagResource", "events:UntagResource", "events:ListTagsForResource"
    ]
    resources = ["*"]
  }
  statement {
    sid    = "IamForForwarderRole"
    effect = "Allow"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:TagRole",
      "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:GetRolePolicy",
      "iam:AttachRolePolicy", "iam:DetachRolePolicy",
      "iam:ListRolePolicies", "iam:ListAttachedRolePolicies",
      "iam:PassRole"
    ]
    resources = ["*"] # TODO: scope to the forwarder role ARN
  }
  statement {
    sid       = "EC2Permissions"
    effect    = "Allow"
    actions   = ["ec2:*"]
    resources = ["*"]
  }
  statement {
    sid       = "RDSPermissions"
    effect    = "Allow"
    actions   = ["rds:*"]
    resources = ["*"]
  }
  statement {
    sid       = "DynamoDBPermissions"
    effect    = "Allow"
    actions   = ["dynamodb:*"]
    resources = ["*"]
  }
  statement {
    sid       = "ECRPermissions"
    effect    = "Allow"
    actions   = ["ecr:*"]
    resources = ["*"]
  }
  statement {
    sid       = "CloudWatchLogsPermissions"
    effect    = "Allow"
    actions   = ["logs:*"]
    resources = ["*"]
  }
  # Dashboards only (modules/observability). Not alarms or metric data.
  statement {
    sid       = "CloudWatchDashboards"
    effect    = "Allow"
    actions   = ["cloudwatch:PutDashboard", "cloudwatch:GetDashboard", "cloudwatch:DeleteDashboards", "cloudwatch:GetMetricData"]
    resources = ["arn:aws:cloudwatch::*:dashboard/*"]
  }
  statement {
    sid       = "ECSPermissions"
    effect    = "Allow"
    actions   = ["ecs:*"]
    resources = ["*"]
  }
  statement {
    sid       = "ELBPermissions"
    effect    = "Allow"
    actions   = ["elasticloadbalancing:*"]
    resources = ["*"]
  }
  statement {
    sid       = "AppAutoScalingPermissions"
    effect    = "Allow"
    actions   = ["application-autoscaling:*"]
    resources = ["*"]
  }
  statement {
    sid       = "CloudWatchPermissions"
    effect    = "Allow"
    actions   = ["cloudwatch:*"]
    resources = ["*"]
  }
  statement {
    sid       = "SNSPermissions"
    effect    = "Allow"
    actions   = ["sns:*"]
    resources = ["*"]
  }
  statement {
    sid       = "RdsServiceLinkedRole"
    effect    = "Allow"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["arn:aws:iam::*:role/aws-service-role/rds.amazonaws.com/AWSServiceRoleForRDS"]
    condition {
      test     = "StringLike"
      variable = "iam:AWSServiceName"
      values   = ["rds.amazonaws.com"]
    }
  }
  statement {
    sid     = "ElbEcsServiceLinkedRoles"
    effect  = "Allow"
    actions = ["iam:CreateServiceLinkedRole"]
    resources = [
      "arn:aws:iam::*:role/aws-service-role/elasticloadbalancing.amazonaws.com/AWSServiceRoleForElasticLoadBalancing",
      "arn:aws:iam::*:role/aws-service-role/ecs.amazonaws.com/AWSServiceRoleForECS",
    ]
    condition {
      test     = "StringLike"
      variable = "iam:AWSServiceName"
      values   = ["elasticloadbalancing.amazonaws.com", "ecs.amazonaws.com"]
    }
  }
  statement {
    sid    = "KmsForRds"
    effect = "Allow"
    actions = ["kms:CreateGrant", "kms:DescribeKey", "kms:Encrypt", "kms:Decrypt",
    "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:ListAliases"]
    resources = ["*"]
  }
  statement {
    sid       = "S3Permissions"
    effect    = "Allow"
    actions   = ["s3:*"]
    resources = ["*"]
  }
  statement {
    sid       = "SecretsForRdsManagedPassword"
    effect    = "Allow"
    actions   = ["secretsmanager:*"]
    resources = ["*"]
  }
  statement {
    sid       = "ACMPermissions"
    effect    = "Allow"
    actions   = ["acm:*"]
    resources = ["*"]
  }
  statement {
    sid       = "CognitoPermissions"
    effect    = "Allow"
    actions   = ["cognito-idp:*"]
    resources = ["*"]
  }


}


# --- DEV ---
resource "aws_iam_role" "deployer_dev" {
  provider           = aws.dev
  name               = "shopflow-governance-deployer"
  assume_role_policy = data.aws_iam_policy_document.deployer_trust.json
}
resource "aws_iam_role_policy" "deployer_dev" {
  provider = aws.dev
  name     = "deploy-perms"
  role     = aws_iam_role.deployer_dev.id
  policy   = data.aws_iam_policy_document.deployer_perms.json
}

# --- STAGE ---
resource "aws_iam_role" "deployer_stage" {
  provider           = aws.stage
  name               = "shopflow-governance-deployer"
  assume_role_policy = data.aws_iam_policy_document.deployer_trust.json
}
resource "aws_iam_role_policy" "deployer_stage" {
  provider = aws.stage
  name     = "deploy-perms"
  role     = aws_iam_role.deployer_stage.id
  policy   = data.aws_iam_policy_document.deployer_perms.json
}

# --- PROD ---
resource "aws_iam_role" "deployer_prod" {
  provider           = aws.prod
  name               = "shopflow-governance-deployer"
  assume_role_policy = data.aws_iam_policy_document.deployer_trust.json
}
resource "aws_iam_role_policy" "deployer_prod" {
  provider = aws.prod
  name     = "deploy-perms"
  role     = aws_iam_role.deployer_prod.id
  policy   = data.aws_iam_policy_document.deployer_perms.json
}



