# app-pipeline.tf - the app team's delivery pipeline (curio-app repo).
#
# Owned by the platform team. The app team owns what runs inside it: the
# buildspec.yml and the tests in the curio-app repo.
#
# Steps 1 and 2 (this file): Source -> Test -> Build. Runs the unit tests on
# every merge to curio-app main, then builds both images for ARM64 and pushes
# them to the dev account's ECR. Nothing is deployed yet.
#
# Next steps, each applied and proven before the next:
#   3. Deploy-Dev + Smoke-Dev: ECS deploy actions in the dev account (needs a
#      deploy role in dev via infra/bootstrap, and a KMS-encrypted artifact bucket
#      for cross-account actions).
#   4. Stage and Prod, once their ECS services exist, with approval before Prod.
#
# Uses from main.tf: data.aws_caller_identity.current, var.region,
# var.connection_arn, var.branch.

locals {
  app_pipeline_name = "curio-app"
  app_test_project  = "curio-app-test"
  app_tags = {
    Application = "curio"
    ManagedBy   = "terraform"
    Owner       = "platform"
  }
}

# ----------------------------------------------------------------------------
# Artifact bucket for the app pipeline only.
# Separate from the infra pipeline's bucket, which holds Terraform plans that can
# contain secrets: the app roles never get access to those. It will also need a
# customer-managed KMS key for the cross-account deploy steps later.
# ----------------------------------------------------------------------------
resource "aws_s3_bucket" "app_artifacts" {
  bucket = "${var.artifact_bucket_name}-app"
  tags   = local.app_tags
}

resource "aws_s3_bucket_versioning" "app_artifacts" {
  bucket = aws_s3_bucket.app_artifacts.id
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "app_artifacts" {
  bucket = aws_s3_bucket.app_artifacts.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_public_access_block" "app_artifacts" {
  bucket                  = aws_s3_bucket.app_artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ----------------------------------------------------------------------------
# Test project role: only what running the unit tests needs.
# Logs for its own log group, read the source artifact, publish test reports.
# No Docker, no ECR, no Terraform state, no access to other accounts.
# ----------------------------------------------------------------------------
data "aws_iam_policy_document" "app_codebuild_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app_test_codebuild" {
  name               = "curio-app-test-codebuild"
  assume_role_policy = data.aws_iam_policy_document.app_codebuild_assume.json
  tags               = local.app_tags
}

data "aws_iam_policy_document" "app_test_codebuild_perms" {
  statement {
    sid     = "OwnBuildLogs"
    actions = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [
      "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/codebuild/${local.app_test_project}",
      "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/codebuild/${local.app_test_project}:*",
    ]
  }
  statement {
    sid       = "ReadSourceArtifact"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:GetBucketLocation", "s3:GetBucketAcl"]
    resources = [aws_s3_bucket.app_artifacts.arn, "${aws_s3_bucket.app_artifacts.arn}/*"]
  }
  statement {
    # CodeBuild creates the report group "<project>-<report name>" on first run.
    sid = "TestReports"
    actions = [
      "codebuild:CreateReportGroup",
      "codebuild:CreateReport",
      "codebuild:UpdateReport",
      "codebuild:BatchPutTestCases",
    ]
    resources = ["arn:aws:codebuild:${var.region}:${data.aws_caller_identity.current.account_id}:report-group/${local.app_test_project}-*"]
  }
}

resource "aws_iam_role_policy" "app_test_codebuild" {
  name   = "curio-app-test-perms"
  role   = aws_iam_role.app_test_codebuild.id
  policy = data.aws_iam_policy_document.app_test_codebuild_perms.json
}

# ----------------------------------------------------------------------------
# Test project: runs curio-app/buildspec.yml with MODE=test (set by the action).
# ARM build image, the same CPU architecture as the Fargate tasks.
# aarch64-standard:3.0 includes Python 3.12, which the buildspec asks for.
# ----------------------------------------------------------------------------
resource "aws_codebuild_project" "app_test" {
  name          = local.app_test_project
  description   = "curio-app unit tests (app team's buildspec, MODE=test)"
  service_role  = aws_iam_role.app_test_codebuild.arn
  build_timeout = 15
  tags          = local.app_tags

  artifacts { type = "CODEPIPELINE" }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-aarch64-standard:3.0"
    type         = "ARM_CONTAINER"
  }

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspec.yml" # read from the curio-app source artifact
  }

  logs_config {
    cloudwatch_logs {
      group_name = "/aws/codebuild/${local.app_test_project}"
    }
  }
}

# ----------------------------------------------------------------------------
# Build project role: build and push the two images into the dev account's ECR.
# Cross-account push needs BOTH this policy and the repository policy on each
# dev repository (modules/ecr and modules/ecs, set from envs/dev). The role name
# is fixed because envs/dev builds this ARN by name.
# ----------------------------------------------------------------------------
locals {
  app_build_project = "curio-app-build"
  dev_ecr_registry  = "${data.aws_ssm_parameter.dev.value}.dkr.ecr.${var.region}.amazonaws.com"
  dev_ecr_repositories = [
    "arn:aws:ecr:${var.region}:${data.aws_ssm_parameter.dev.value}:repository/dev-curio-web",
    "arn:aws:ecr:${var.region}:${data.aws_ssm_parameter.dev.value}:repository/dev-curio-api",
  ]
}

resource "aws_iam_role" "app_build_codebuild" {
  name               = "curio-app-build-codebuild"
  assume_role_policy = data.aws_iam_policy_document.app_codebuild_assume.json
  tags               = local.app_tags
}

data "aws_iam_policy_document" "app_build_codebuild_perms" {
  statement {
    sid     = "OwnBuildLogs"
    actions = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [
      "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/codebuild/${local.app_build_project}",
      "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/codebuild/${local.app_build_project}:*",
    ]
  }
  statement {
    # Reads the source artifact and writes build_output (the imagedefinitions files).
    sid       = "Artifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketLocation", "s3:GetBucketAcl"]
    resources = [aws_s3_bucket.app_artifacts.arn, "${aws_s3_bucket.app_artifacts.arn}/*"]
  }
  statement {
    # Account-level call with no resource ARN. The token it returns only works
    # on repositories this role is allowed to use.
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    sid = "PushToDevRepositories"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:DescribeImages",
    ]
    resources = local.dev_ecr_repositories
  }
  statement {
    # The buildspec's reports section is shared with MODE=test; harmless here.
    sid = "TestReports"
    actions = [
      "codebuild:CreateReportGroup",
      "codebuild:CreateReport",
      "codebuild:UpdateReport",
      "codebuild:BatchPutTestCases",
    ]
    resources = ["arn:aws:codebuild:${var.region}:${data.aws_caller_identity.current.account_id}:report-group/${local.app_build_project}-*"]
  }
}

resource "aws_iam_role_policy" "app_build_codebuild" {
  name   = "curio-app-build-perms"
  role   = aws_iam_role.app_build_codebuild.id
  policy = data.aws_iam_policy_document.app_build_codebuild_perms.json
}

# ----------------------------------------------------------------------------
# Build project: runs curio-app/buildspec.yml with MODE=build (set by the action).
# Native ARM build (no emulation), privileged for the Docker daemon.
# ----------------------------------------------------------------------------
resource "aws_codebuild_project" "app_build" {
  name          = local.app_build_project
  description   = "curio-app image build and push to dev ECR (app team's buildspec, MODE=build)"
  service_role  = aws_iam_role.app_build_codebuild.arn
  build_timeout = 30
  tags          = local.app_tags

  artifacts { type = "CODEPIPELINE" }

  environment {
    compute_type    = "BUILD_GENERAL1_SMALL"
    image           = "aws/codebuild/amazonlinux-aarch64-standard:3.0"
    type            = "ARM_CONTAINER"
    privileged_mode = true

    environment_variable {
      name  = "ECR_REGISTRY"
      value = local.dev_ecr_registry
    }
    environment_variable {
      name  = "WEB_REPOSITORY"
      value = "dev-curio-web"
    }
    environment_variable {
      name  = "API_REPOSITORY"
      value = "dev-curio-api"
    }
  }

  source {
    type      = "CODEPIPELINE"
    buildspec = "buildspec.yml" # read from the curio-app source artifact
  }

  logs_config {
    cloudwatch_logs {
      group_name = "/aws/codebuild/${local.app_build_project}"
    }
  }
}

# ----------------------------------------------------------------------------
# Pipeline role: start the app's builds, use the GitHub connection, and read
# and write its own artifact bucket. Nothing else.
# ----------------------------------------------------------------------------
data "aws_iam_policy_document" "app_codepipeline_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["codepipeline.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "app_codepipeline" {
  name               = "curio-app-codepipeline"
  assume_role_policy = data.aws_iam_policy_document.app_codepipeline_assume.json
  tags               = local.app_tags
}

data "aws_iam_policy_document" "app_codepipeline_perms" {
  statement {
    sid       = "Artifacts"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:GetBucketLocation", "s3:ListBucket"]
    resources = [aws_s3_bucket.app_artifacts.arn, "${aws_s3_bucket.app_artifacts.arn}/*"]
  }
  statement {
    sid       = "RunAppBuilds"
    actions   = ["codebuild:StartBuild", "codebuild:BatchGetBuilds"]
    resources = [aws_codebuild_project.app_test.arn, aws_codebuild_project.app_build.arn]
  }
  statement {
    sid       = "UseGitHubConnection"
    actions   = ["codestar-connections:UseConnection", "codeconnections:UseConnection"]
    resources = [var.connection_arn]
  }
}

resource "aws_iam_role_policy" "app_codepipeline" {
  name   = "curio-app-codepipeline-perms"
  role   = aws_iam_role.app_codepipeline.id
  policy = data.aws_iam_policy_document.app_codepipeline_perms.json
}

# ----------------------------------------------------------------------------
# The pipeline. Starts on every push to var.branch in the curio-app repo.
# ----------------------------------------------------------------------------
variable "app_repo" {
  default = ""
}
resource "aws_codepipeline" "app" {
  name          = local.app_pipeline_name
  role_arn      = aws_iam_role.app_codepipeline.arn
  pipeline_type = "V2"
  tags          = local.app_tags

  # A new or updated pipeline starts a run straight away. Wait until its role
  # policy is in place, or the first run fails on permissions (seen 2026-12-13).
  depends_on = [aws_iam_role_policy.app_codepipeline]

  artifact_store {
    type     = "S3"
    location = aws_s3_bucket.app_artifacts.bucket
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
      output_artifacts = ["source_output"]
      configuration = {
        ConnectionArn    = var.connection_arn
        FullRepositoryId = var.app_repo
        BranchName       = var.branch
        DetectChanges    = "true"
      }
    }
  }

  stage {
    name = "Test"
    action {
      name            = "Unit-Tests"
      category        = "Test"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      input_artifacts = ["source_output"]
      configuration = {
        ProjectName          = aws_codebuild_project.app_test.name
        EnvironmentVariables = jsonencode([{ name = "MODE", value = "test", type = "PLAINTEXT" }])
      }
    }
  }

  stage {
    name = "Build"
    action {
      name             = "Build-Images"
      category         = "Build"
      owner            = "AWS"
      provider         = "CodeBuild"
      version          = "1"
      input_artifacts  = ["source_output"]
      output_artifacts = ["build_output"] # imagedefinitions-web.json, imagedefinitions-api.json
      configuration = {
        ProjectName = aws_codebuild_project.app_build.name
        EnvironmentVariables = jsonencode([
          { name = "MODE", value = "build", type = "PLAINTEXT" },
          { name = "COMMIT_ID", value = "#{SourceVariables.CommitId}", type = "PLAINTEXT" },
        ])
      }
    }
  }
}
