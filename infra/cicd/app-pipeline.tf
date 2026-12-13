# app-pipeline.tf - the app team's delivery pipeline (curio-app repo).
#
# Owned by the platform team. The app team owns what runs inside it: the
# buildspec.yml and the tests in the curio-app repo.
#
# This file: Source -> Test -> Build -> Deploy-Dev (web + API, then smoke test).
# Runs the unit tests on every merge to curio-app main, builds both images for
# ARM64, pushes them to the dev account's ECR, deploys them to the dev ECS
# services and checks the dev site from outside.
#
# Deploy-Dev depends on resources outside this stack:
#   - infra/bootstrap: the curio-app-deploy role in dev (apply bootstrap first)
#   - envs/dev: the ECR push policies, and ignore_changes on the ECS services
#
# Next: Stage and Prod (commented out below), once their ECS services exist.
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
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.app_artifacts.arn
    }
    bucket_key_enabled = true
  }
}

# ----------------------------------------------------------------------------
# KMS key for the artifacts. Cross-account actions (the ECS deploy in the dev
# account) can't read objects encrypted with the S3-managed key, so CodePipeline
# needs a customer-managed key that the dev deploy role is allowed to use.
# ----------------------------------------------------------------------------
locals {
  dev_deploy_role_arn = "arn:aws:iam::${data.aws_ssm_parameter.dev.value}:role/curio-app-deploy"
}

data "aws_iam_policy_document" "app_artifacts_key" {
  # checkov:skip=CKV_AWS_109: standard KMS key policy. "kms:*" for the account root delegates access control to IAM policies; without it the key becomes unmanageable.
  # checkov:skip=CKV_AWS_111: same account-root statement; "*" in a key policy means this key only.
  # checkov:skip=CKV_AWS_356: in a KMS key policy, Resource "*" refers to the key the policy is attached to.

  # Key administration stays with this account (IAM policies decide who).
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
  # The dev deploy role only decrypts. Principal = the dev account, narrowed
  # to the one role, so this works before the role exists.
  statement {
    sid       = "DevDeployRoleDecrypt"
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_ssm_parameter.dev.value}:root"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = [local.dev_deploy_role_arn]
    }
  }
}

resource "aws_kms_key" "app_artifacts" {
  description         = "curio-app pipeline artifacts (cross-account deploys)"
  enable_key_rotation = true
  policy              = data.aws_iam_policy_document.app_artifacts_key.json
  tags                = local.app_tags
}

resource "aws_kms_alias" "app_artifacts" {
  name          = "alias/curio-app-artifacts" # infra/bootstrap's deploy role matches on this alias
  target_key_id = aws_kms_key.app_artifacts.key_id
}

# Let the dev deploy role read the artifacts (imagedefinitions files).
data "aws_iam_policy_document" "app_artifacts_bucket" {
  statement {
    sid       = "DevDeployRoleRead"
    actions   = ["s3:GetObject", "s3:GetObjectVersion"]
    resources = ["${aws_s3_bucket.app_artifacts.arn}/*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_ssm_parameter.dev.value}:root"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = [local.dev_deploy_role_arn]
    }
  }
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.app_artifacts.arn, "${aws_s3_bucket.app_artifacts.arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "app_artifacts" {
  bucket = aws_s3_bucket.app_artifacts.id
  policy = data.aws_iam_policy_document.app_artifacts_bucket.json

  # The policy must not race the public access block.
  depends_on = [aws_s3_bucket_public_access_block.app_artifacts]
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
    sid       = "ArtifactKey"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = [aws_kms_key.app_artifacts.arn]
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
  name           = local.app_test_project
  description    = "curio-app unit tests (app team's buildspec, MODE=test)"
  service_role   = aws_iam_role.app_test_codebuild.arn
  build_timeout  = 15
  encryption_key = aws_kms_key.app_artifacts.arn
  tags           = local.app_tags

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
    sid       = "ArtifactKey"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = [aws_kms_key.app_artifacts.arn]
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
  # checkov:skip=CKV_AWS_316: privileged mode is required to run the Docker daemon for docker build. The project only builds from the app team's reviewed main branch.
  name           = local.app_build_project
  description    = "curio-app image build and push to dev ECR (app team's buildspec, MODE=build)"
  service_role   = aws_iam_role.app_build_codebuild.arn
  build_timeout  = 30
  encryption_key = aws_kms_key.app_artifacts.arn
  tags           = local.app_tags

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
# Smoke test: platform-owned checks against the deployed site, from outside.
# Inline buildspec, so the checks live here with the pipeline, not in the app
# repo. Read-only GETs only, so the same test is safe to run against Prod.
#
# What it checks without signing in (verified against dev on 2026-12-13):
#   /            200 and the landing page text   (public listener rule)
#   /signed-out  200 and the signed-out text     (public listener rule)
#   /courses     302 to the Cognito sign-in page (proves sign-in still guards it)
# /health is NOT checked here: from outside it also redirects to Cognito,
# because only / and /signed-out are public. Target health checks still work,
# since they don't go through the listener.
# ----------------------------------------------------------------------------
locals {
  app_smoke_project = "curio-app-smoke"
}

resource "aws_iam_role" "app_smoke_codebuild" {
  name               = "curio-app-smoke-codebuild"
  assume_role_policy = data.aws_iam_policy_document.app_codebuild_assume.json
  tags               = local.app_tags
}

data "aws_iam_policy_document" "app_smoke_codebuild_perms" {
  statement {
    sid     = "OwnBuildLogs"
    actions = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [
      "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/codebuild/${local.app_smoke_project}",
      "arn:aws:logs:${var.region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/codebuild/${local.app_smoke_project}:*",
    ]
  }
  statement {
    # CodePipeline hands every CodeBuild action an input artifact.
    sid       = "ReadInputArtifact"
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:GetBucketLocation", "s3:GetBucketAcl"]
    resources = [aws_s3_bucket.app_artifacts.arn, "${aws_s3_bucket.app_artifacts.arn}/*"]
  }
  statement {
    sid       = "ArtifactKey"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = [aws_kms_key.app_artifacts.arn]
  }
}

resource "aws_iam_role_policy" "app_smoke_codebuild" {
  name   = "curio-app-smoke-perms"
  role   = aws_iam_role.app_smoke_codebuild.id
  policy = data.aws_iam_policy_document.app_smoke_codebuild_perms.json
}

resource "aws_codebuild_project" "app_smoke" {
  name           = local.app_smoke_project
  description    = "Platform smoke test against a deployed Curio environment (BASE_URL from the action)"
  service_role   = aws_iam_role.app_smoke_codebuild.arn
  build_timeout  = 10
  encryption_key = aws_kms_key.app_artifacts.arn
  tags           = local.app_tags

  artifacts { type = "CODEPIPELINE" }

  environment {
    compute_type = "BUILD_GENERAL1_SMALL"
    image        = "aws/codebuild/amazonlinux-aarch64-standard:3.0"
    type         = "ARM_CONTAINER"
  }

  source {
    type      = "CODEPIPELINE"
    buildspec = <<-YAML
      version: 0.2
      phases:
        build:
          commands:
            - |
              set -u
              : "$${BASE_URL:?BASE_URL must be set by the pipeline action}"
              echo "smoke test against $BASE_URL"

              # New tasks can take a couple of minutes to pass ALB health checks.
              # Retry the first page for up to ~3 minutes before giving up.
              ready=0
              for i in $(seq 1 18); do
                code=$(curl -s -o /dev/null -w '%%{http_code}' --max-time 10 "$BASE_URL/")
                if [ "$code" = "200" ]; then ready=1; break; fi
                echo "  / returned $code, retry $i/18 in 10s"; sleep 10
              done
              [ "$ready" = "1" ] || { echo "FAIL: / never returned 200"; exit 1; }

              fail=0
              check_page () {   # $1 = path, $2 = text the page must contain
                body=$(curl -s --max-time 10 -w '\n%%{http_code}' "$BASE_URL$1")
                code=$(printf '%s' "$body" | tail -n1)
                if [ "$code" = "200" ] && printf '%s' "$body" | grep -q "$2"; then
                  echo "PASS $1 -> 200, contains '$2'"
                else
                  echo "FAIL $1 -> $code, or missing '$2'"; fail=1
                fi
              }
              check_page "/"           "Learning that fits your work"
              check_page "/signed-out" "Enjoy your break"

              # Protected page, signed out: must redirect to Cognito, never 200.
              out=$(curl -s -o /dev/null --max-time 10 -w '%%{http_code} %%{redirect_url}' "$BASE_URL/courses")
              code=$${out%% *}; location=$${out#* }
              case "$code $location" in
                30[1237]\ *amazoncognito.com*) echo "PASS /courses -> $code to Cognito sign-in" ;;
                *) echo "FAIL /courses -> $code $location (expected a redirect to Cognito)"; fail=1 ;;
              esac

              [ "$fail" = "0" ] || { echo "smoke test FAILED"; exit 1; }
              echo "smoke test passed"
    YAML
  }

  logs_config {
    cloudwatch_logs {
      group_name = "/aws/codebuild/${local.app_smoke_project}"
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
    resources = [aws_codebuild_project.app_test.arn, aws_codebuild_project.app_build.arn, aws_codebuild_project.app_smoke.arn]
  }
  statement {
    sid       = "ArtifactKey"
    actions   = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:DescribeKey"]
    resources = [aws_kms_key.app_artifacts.arn]
  }
  statement {
    # Deploy-Dev's ECS actions run as this role in the dev account.
    sid       = "AssumeDevDeployRole"
    actions   = ["sts:AssumeRole"]
    resources = [local.dev_deploy_role_arn]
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

    # Customer-managed key, so the dev deploy role can decrypt the artifacts.
    encryption_key {
      id   = aws_kms_alias.app_artifacts.arn
      type = "KMS"
    }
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

  stage {
    name = "Deploy-Dev"
    action {
      name            = "Deploy-Web"
      category        = "Deploy"
      owner           = "AWS"
      provider        = "ECS"
      version         = "1"
      run_order       = 1
      input_artifacts = ["build_output"]
      role_arn        = local.dev_deploy_role_arn # curio-app-deploy, in the dev account (infra/bootstrap)
      configuration = {
        ClusterName = "dev-curio"
        ServiceName = "dev-curio-web"
        FileName    = "imagedefinitions-web.json"
      }
    }
    action {
      name            = "Deploy-API"
      category        = "Deploy"
      owner           = "AWS"
      provider        = "ECS"
      version         = "1"
      run_order       = 1
      input_artifacts = ["build_output"]
      role_arn        = local.dev_deploy_role_arn
      configuration = {
        ClusterName = "dev-curio"
        ServiceName = "dev-curio-api"
        FileName    = "imagedefinitions-api.json"
      }
    }
    action {
      name            = "Smoke-Test"
      category        = "Test"
      owner           = "AWS"
      provider        = "CodeBuild"
      version         = "1"
      run_order       = 2
      input_artifacts = ["source_output"]
      configuration = {
        ProjectName = aws_codebuild_project.app_smoke.name
        EnvironmentVariables = jsonencode([
          { name = "BASE_URL", value = "https://dev.curio.rrdog.people.aws.dev", type = "PLAINTEXT" },
        ])
      }
    }
  }

  # Stage and Prod: remove the "#" once each environment has ECS services, a
  # curio-app-deploy role (bootstrap), access to the image built in dev, and
  # key and bucket policy entries like dev's. Prod waits for a manual approval.

  # stage {
  #   name = "Deploy-Stage"
  #   # Same three actions as Deploy-Dev, with:
  #   #   ClusterName = "stage-curio", ServiceName = "stage-curio-web" / "stage-curio-api",
  #   #   role_arn = "<stage deploy role ARN>",
  #   #   BASE_URL = "https://stage.curio.rrdog.people.aws.dev"
  # }

  # stage {
  #   name = "Approve-Prod"
  #   action {
  #     name     = "Approve"
  #     category = "Approval"
  #     owner    = "AWS"
  #     provider = "Manual"
  #     version  = "1"
  #   }
  # }

  # stage {
  #   name = "Deploy-Prod"
  #   # Same three actions as Deploy-Dev, with:
  #   #   ClusterName = "prod-curio", ServiceName = "prod-curio-web" / "prod-curio-api",
  #   #   role_arn = "<prod deploy role ARN>",
  #   #   BASE_URL = "https://prod.curio.rrdog.people.aws.dev"
  # }
}
