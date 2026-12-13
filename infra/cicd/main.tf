# main.tf — the CI/CD stack.
# Flow: Source(merge->main) -> Test(validate) -> Dev(plan->apply)
#       -> Stage(plan->apply) -> Prod(plan->approval->apply).
# One CodeBuild project, reused; each action passes ENV + MODE. The plan action
# exports a saved tfplan artifact that the apply action consumes, so apply does
# exactly what was planned/reviewed.

data "aws_caller_identity" "current" {}

# Account IDs from SSM (same scheme as the env stacks) -> deployer-role ARNs
# CodeBuild is allowed to assume.
data "aws_ssm_parameter" "dev" { name = "/shopflow/accounts/dev" }
data "aws_ssm_parameter" "stage" { name = "/shopflow/accounts/stage" }
data "aws_ssm_parameter" "prod" { name = "/shopflow/accounts/prod" }

locals {
  deployer_role_arns = [
    "arn:aws:iam::${data.aws_ssm_parameter.dev.value}:role/${var.deployer_role_name}",
    "arn:aws:iam::${data.aws_ssm_parameter.stage.value}:role/${var.deployer_role_name}",
    "arn:aws:iam::${data.aws_ssm_parameter.prod.value}:role/${var.deployer_role_name}",
  ]
}

# ----------------------------------------------------------------------------
# Artifact bucket
# ----------------------------------------------------------------------------
resource "aws_s3_bucket" "artifacts" {
  bucket = var.artifact_bucket_name
}
resource "aws_s3_bucket_versioning" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "artifacts" {
  bucket = aws_s3_bucket.artifacts.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}
resource "aws_s3_bucket_public_access_block" "artifacts" {
  bucket                  = aws_s3_bucket.artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ----------------------------------------------------------------------------
# CodeBuild service role (runs Terraform; assumes the spoke deployer roles)
# ----------------------------------------------------------------------------
data "aws_iam_policy_document" "codebuild_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
  }
}
resource "aws_iam_role" "codebuild" {
  name               = var.codebuild_role_name
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
}
data "aws_iam_policy_document" "codebuild_perms" {
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["*"]
  }
  statement {
    sid       = "Artifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketLocation", "s3:ListBucket"]
    resources = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]
  }
  statement {
    sid       = "TerraformState"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket", "s3:GetBucketLocation"]
    resources = ["arn:aws:s3:::${var.state_bucket_name}", "arn:aws:s3:::${var.state_bucket_name}/*"]
  }
  statement {
    sid     = "AccountIdParams"
    actions = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = [
      "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/shopflow/accounts/*",
      # Non-secret env config kept out of the public repo (e.g. ALB ingress allowlist).
      "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/shopflow/config/*",
    ]
  }
  statement {
    sid       = "AssumeSpokeDeployers"
    actions   = ["sts:AssumeRole"]
    resources = local.deployer_role_arns
  }
}
resource "aws_iam_role_policy" "codebuild" {
  name   = "codebuild-perms"
  role   = aws_iam_role.codebuild.id
  policy = data.aws_iam_policy_document.codebuild_perms.json
}

# ----------------------------------------------------------------------------
# CodePipeline service role
# ----------------------------------------------------------------------------
data "aws_iam_policy_document" "codepipeline_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codepipeline.amazonaws.com"]
    }
  }
}
resource "aws_iam_role" "codepipeline" {
  name               = "shopflow-codepipeline"
  assume_role_policy = data.aws_iam_policy_document.codepipeline_assume.json
}
data "aws_iam_policy_document" "codepipeline_perms" {
  statement {
    sid       = "Artifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketLocation", "s3:ListBucket"]
    resources = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]
  }
  statement {
    sid       = "RunBuilds"
    actions   = ["codebuild:StartBuild", "codebuild:BatchGetBuilds"]
    resources = [aws_codebuild_project.tf.arn, aws_codebuild_project.tf_global.arn]
  }
  statement {
    sid       = "UseGitHubConnection"
    actions   = ["codestar-connections:UseConnection", "codeconnections:UseConnection"]
    resources = [var.connection_arn]
  }
}
resource "aws_iam_role_policy" "codepipeline" {
  name   = "codepipeline-perms"
  role   = aws_iam_role.codepipeline.id
  policy = data.aws_iam_policy_document.codepipeline_perms.json
}

# ----------------------------------------------------------------------------
# One CodeBuild project, reused by every action (ENV + MODE set per action)
# ----------------------------------------------------------------------------
resource "aws_codebuild_project" "tf" {
  name         = "curio-terraform"
  service_role = aws_iam_role.codebuild.arn
  tags = {
    "ManagedBy" : "Terraform"
    "Application" : "curio"
  }

  artifacts { type = "CODEPIPELINE" }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    type         = "LINUX_CONTAINER"
  }

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspec.yml"
  }
}

# ----------------------------------------------------------------------------
# The pipeline. Each deploy env = a plan action (saves tfplan artifact) then an
# apply action (consumes it). Prod inserts a manual approval between them.
# ----------------------------------------------------------------------------
resource "aws_codepipeline" "this" {
  name          = "curio"
  role_arn      = aws_iam_role.codepipeline.arn
  pipeline_type = "V2"

  artifact_store {
    type     = "S3"
    location = aws_s3_bucket.artifacts.bucket
  }

  stage {
    name = "Source"
    action {
      name             = "Source"
      namespace        = "SourceVariables"
      category         = "Source"
      owner            = "AWS"
      provider         = "CodeStarSourceConnection"
      version          = "1"
      output_artifacts = ["source"]
      configuration = {
        ConnectionArn    = var.connection_arn
        FullRepositoryId = var.repo
        BranchName       = var.branch
        DetectChanges    = "true"
      }
    }
  }
  stage {
    name = "Test"
    action {
      name            = "Validate-Global"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      run_order       = 1
      input_artifacts = ["source"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf_global.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "global", type = "PLAINTEXT" }, { name = "MODE", value = "validate", type = "PLAINTEXT" }])
      }
    }
    action {
      name            = "Validate-Dev"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      run_order       = 1
      input_artifacts = ["source"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "dev", type = "PLAINTEXT" }, { name = "MODE", value = "validate", type = "PLAINTEXT" }])
      }
    }

    action {
      name            = "Validate-Stage"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      run_order       = 1
      input_artifacts = ["source"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "stage", type = "PLAINTEXT" }, { name = "MODE", value = "validate", type = "PLAINTEXT" }])
      }
    }
    action {
      name            = "Validate-Prod"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      run_order       = 1
      input_artifacts = ["source"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "prod", type = "PLAINTEXT" }, { name = "MODE", value = "validate", type = "PLAINTEXT" }])
      }
    }
  }
  stage {
    name = "Deploy-Global"
    action {
      name             = "Plan"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      run_order        = 1
      input_artifacts  = ["source"]
      output_artifacts = ["global_plan"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf_global.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "global", type = "PLAINTEXT" }, { name = "MODE", value = "plan", type = "PLAINTEXT" }, { name = "COMMIT_MESSAGE", value = "#{SourceVariables.CommitMessage}", type = "PLAINTEXT" }])
      }
    }
    action {
      name      = "Approve"
      category  = "Approval"
      owner     = "AWS"
      provider  = "Manual"
      version   = "1"
      run_order = 2
    }
    action {
      name            = "Apply"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      run_order       = 3
      input_artifacts = ["global_plan"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf_global.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "global", type = "PLAINTEXT" }, { name = "MODE", value = "apply", type = "PLAINTEXT" }])
      }
    }
  }
  stage {
    name = "Deploy-Dev"
    action {
      name             = "Plan"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      run_order        = 1
      input_artifacts  = ["source"]
      output_artifacts = ["dev_plan"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "dev", type = "PLAINTEXT" }, { name = "MODE", value = "plan", type = "PLAINTEXT" }, { name = "COMMIT_MESSAGE", value = "#{SourceVariables.CommitMessage}", type = "PLAINTEXT" }])

      }
    }
    action {
      name            = "Apply"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      run_order       = 2
      input_artifacts = ["dev_plan"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "dev", type = "PLAINTEXT" }, { name = "MODE", value = "apply", type = "PLAINTEXT" }])
      }
    }
  }

  stage {
    name = "Deploy-Stage"
    action {
      name             = "Plan"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      run_order        = 1
      input_artifacts  = ["source"]
      output_artifacts = ["stage_plan"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "stage", type = "PLAINTEXT" }, { name = "MODE", value = "plan", type = "PLAINTEXT" }, { name = "COMMIT_MESSAGE", value = "#{SourceVariables.CommitMessage}", type = "PLAINTEXT" }])

      }
    }
    action {
      name            = "Apply"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      run_order       = 2
      input_artifacts = ["stage_plan"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "stage", type = "PLAINTEXT" }, { name = "MODE", value = "apply", type = "PLAINTEXT" }])
      }
    }
  }

  stage {
    name = "Deploy-Prod"
    action {
      name             = "Plan"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      run_order        = 1
      input_artifacts  = ["source"]
      output_artifacts = ["prod_plan"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "prod", type = "PLAINTEXT" }, { name = "MODE", value = "plan", type = "PLAINTEXT" }, { name = "COMMIT_MESSAGE", value = "#{SourceVariables.CommitMessage}", type = "PLAINTEXT" }])

      }
    }
    action {
      name      = "Approve"
      category  = "Approval"
      owner     = "AWS"
      provider  = "Manual"
      version   = "1"
      run_order = 2
    }
    action {
      name            = "Apply"
      category        = "Build"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      run_order       = 3
      input_artifacts = ["prod_plan"]
      configuration = {
        ProjectName          = aws_codebuild_project.tf.name
        EnvironmentVariables = jsonencode([{ name = "ENV", value = "prod", type = "PLAINTEXT" }, { name = "MODE", value = "apply", type = "PLAINTEXT" }])
      }
    }
  }
}

output "codebuild_role_arn" {
  description = "Trusted by the spoke deployer roles (see bootstrap/deployer-roles.tf)."
  value       = aws_iam_role.codebuild.arn
}

# ----------------------------------------------------------------------------
# Governance CodeBuild role (runs infra/global only). Kept separate from
# shopflow-codebuild so the dev/stage/prod jobs cannot change governance.
# ----------------------------------------------------------------------------

locals {
  acct  = data.aws_caller_identity.current.account_id
  state = "arn:aws:s3:::${var.state_bucket_name}"
}


resource "aws_iam_role" "governance_codebuild" {
  name               = var.governance_codebuild_role_name
  assume_role_policy = data.aws_iam_policy_document.codebuild_assume.json
}


data "aws_iam_policy_document" "governance_codebuild_perms" {
  # CodeBuild's own build logs
  statement {
    sid       = "BuildLogs"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:${var.region}:${local.acct}:log-group:/aws/codebuild/*"]
  }

  # Pipeline artifacts (source in, tfplan out/in)
  statement {
    sid       = "Artifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketLocation", "s3:ListBucket"]
    resources = [aws_s3_bucket.artifacts.arn, "${aws_s3_bucket.artifacts.arn}/*"]
  }

  # Global's own state file only, not the env state keys
  statement {
    sid       = "GlobalStateObject"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.state}/env/global/*"]
  }

  # Global manages the state bucket itself, so refresh reads all its config
  statement {
    sid       = "StateBucketConfig"
    actions   = ["s3:ListBucket", "s3:Get*", "s3:PutBucketVersioning", "s3:PutBucketTagging"]
    resources = [local.state]
  }

  # Seed parameters (account IDs, org ID)
  statement {
    sid     = "SeedParams"
    actions = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = [
      "arn:aws:ssm:${var.region}:${local.acct}:parameter/shopflow/accounts/*",
      "arn:aws:ssm:${var.region}:${local.acct}:parameter/curio/accounts/*",
    ]
  }

  # Org Config rules. Config rule ARNs carry generated IDs, so Resource "*".
  statement {
    sid = "ConfigRules"
    actions = [
      "config:PutOrganizationConfigRule",
      "config:DeleteOrganizationConfigRule",
      "config:DescribeOrganizationConfigRules",
      "config:DescribeOrganizationConfigRuleStatuses",
      "config:GetOrganizationConfigRuleDetailedStatus",
      "config:PutConfigRule",
      "config:DeleteConfigRule",
      "config:DescribeConfigRules",
      "config:TagResource",
      "config:UntagResource",
      "config:ListTagsForResource",
    ]
    resources = ["*"]
  }

  # Org reads that Config org rules call behind the scenes (verify in CloudTrail)
  statement {
    sid = "OrgReadForConfig"
    actions = [
      "organizations:DescribeOrganization",
      "organizations:ListAccounts",
      "organizations:ListAWSServiceAccessForOrganization",
      "organizations:ListDelegatedAdministrators",
    ]
    resources = ["*"]
  }

  # Central alert bus, its policy, rule and target
  statement {
    sid     = "CentralAlertBus"
    actions = ["events:*"]
    resources = [
      "arn:aws:events:${var.region}:${local.acct}:event-bus/shopflow-config-alerts",
      "arn:aws:events:${var.region}:${local.acct}:rule/shopflow-config-alerts/*",
    ]
  }

  # Alert topic, policy, subscription
  statement {
    sid     = "AlertTopic"
    actions = ["sns:*"]
    resources = [
      "arn:aws:sns:${var.region}:${local.acct}:config-rule-alerts",
      "arn:aws:sns:${var.region}:${local.acct}:config-rule-alerts:*",
    ]
  }

  # Hosted zone + query logging. CreateHostedZone has no resource-level scoping.
  statement {
    sid       = "Route53"
    actions   = ["route53:*"]
    resources = ["*"]
  }

  # Route 53 query log group (must live in us-east-1)
  statement {
    sid     = "Route53LogGroup"
    actions = ["logs:*"]
    resources = [
      "arn:aws:logs:us-east-1:${local.acct}:log-group:/aws/route53/*",
      "arn:aws:logs:us-east-1:${local.acct}:log-group:/aws/route53/*:*",
    ]
  }

  # Log resource policies and DescribeLogGroups are account-level, no ARN to scope
  statement {
    sid = "LogAccountLevel"
    actions = [
      "logs:PutResourcePolicy",
      "logs:DeleteResourcePolicy",
      "logs:DescribeResourcePolicies",
      "logs:DescribeLogGroups",
    ]
    resources = ["*"]
  }

  # spoke-alerting.tf deploys into dev/stage/prod through the deployer roles
  statement {
    sid       = "AssumeSpokeDeployers"
    actions   = ["sts:AssumeRole"]
    resources = local.deployer_role_arns
  }

  # Guardrail: the pipeline can never delete the bucket holding all state
  statement {
    sid       = "DenyStateBucketDelete"
    effect    = "Deny"
    actions   = ["s3:DeleteBucket", "s3:DeleteBucketPolicy", "s3:PutBucketPolicy"]
    resources = [local.state]
  }
}


resource "aws_iam_role_policy" "governance_codebuild" {
  name   = "governance-codebuild-perms"
  role   = aws_iam_role.governance_codebuild.id
  policy = data.aws_iam_policy_document.governance_codebuild_perms.json
}


resource "aws_codebuild_project" "tf_global" {
  name         = "curio-terraform-global"
  service_role = aws_iam_role.governance_codebuild.arn

  artifacts { type = "CODEPIPELINE" }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    type         = "LINUX_CONTAINER"
  }

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspec.yml"
  }
}