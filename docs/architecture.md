# ShopFlow Architecture

ShopFlow is a 3-tier e-commerce platform I use to practice solutions architecture and DevOps on AWS. This is the standalone architecture reference for the repository.

## Tiers
1. **Web tier.** FastAPI with Jinja2, server-rendered HTML, running on ECS Fargate behind a public Application Load Balancer. It serves the storefront and calls the API.
2. **App tier.** A FastAPI REST API on ECS Fargate in private subnets, behind an internal ALB. It holds the business logic: catalog, cart, checkout, orders, and users.
3. **Data tier.** Aurora PostgreSQL Serverless v2 in private subnets, Multi-AZ. It is the transactional store for orders, order items, customers, inventory, and loyalty points.

Access between tiers is controlled by security-group references (web SG to internal ALB SG to app SG to database SG), not by CIDR rules. ECS tasks run in private subnets, and the load-balancer target groups use the `ip` target type, which Fargate requires.

## Data stores
ShopFlow uses more than one database, each chosen for a specific access pattern. The full reasoning and the interconnection diagram are in `docs/adr/database_adr.md`. In short:
- **Aurora PostgreSQL:** orders, order items, customers, inventory, loyalty points.
- **DynamoDB:** the product catalog read by product id, and carts with a TTL.
- **OpenSearch:** keyword product search, kept in sync from DynamoDB by a stream and a Lambda.
- **S3 and CloudFront (OAC):** product images.
- **Cognito:** authentication, for both guest and signed-in shoppers.

## Supporting services
- **SQS and Lambda:** asynchronous order processing, so checkout returns quickly.
- **Secrets Manager:** database credentials, with rotation.
- **CloudWatch and X-Ray:** metrics, logs, dashboards, alarms, and tracing.
- **WAF:** protection at the public edge.

## Environments
There are three environments, dev, stage, and prod, each in its own AWS account. Changes promote through the pipeline in that order, with a manual approval before prod. Each environment has its own VPC.

## Delivery
- **Infrastructure:** Terraform, with remote state in S3 and native S3 state locking. Reusable modules live under `infra/modules/`, and per-environment stacks under `infra/envs/`.
- **Pipeline:** AWS CodePipeline and CodeBuild run Terraform. A validate stage runs fmt, validate, checkov, trivy, and terraform test. Each environment then runs a plan and an apply, with the saved plan passed from plan to apply so apply does exactly what was reviewed. Prod waits for manual approval.
- **Application:** container images are built and scanned in CI, pushed to Amazon ECR, and deployed to ECS.

## Why CodePipeline and not GitHub Actions
The first version used GitHub Actions with OIDC federation to AWS. The lab accounts sit in an organization whose policy blocks external OIDC federation, so the pipeline could not assume a role from GitHub. CodePipeline with CodeBuild runs inside AWS and authenticates with an IAM service role, which sidesteps that restriction. The GitHub-OIDC design is kept in `infra/bootstrap` as a reference, since it works in any organization that allows external federation.

## Architecture decisions
The significant decisions are recorded as ADRs under `docs/adr/`.

> This describes the target architecture. Parts are still being built, so the repository may not yet contain everything described here.
