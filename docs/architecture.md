# Curio Architecture

Curio is a corporate learning management system (LMS) that I use to practice solutions architecture and DevOps on AWS. A company uses it to train its own employees: administrators and managers assign courses with due dates, learners work through what is assigned to them, instructors build courses and grade assignments, and managers see completion. Nothing is bought. This is the standalone architecture reference for the repository.

## Tiers
1. **Web tier.** FastAPI with Jinja2, server-rendered HTML, running on ECS Fargate behind a public Application Load Balancer. It serves the learner, instructor, manager and admin pages, and calls the API.
2. **App tier.** A FastAPI REST API on ECS Fargate in private subnets, behind an internal ALB. It holds the business logic: catalog, search, assignment, enrollment status, content access, progress, assignments and grading, and reporting.
3. **Data tier.** Aurora PostgreSQL Serverless v2 in private subnets, Multi-AZ. It is the transactional store for users, groups, enrollments (assigned courses and due dates), assignments, submissions, and grades.

Access between tiers is controlled by security-group references (web SG to internal ALB SG to app SG to database SG), not by CIDR rules. ECS tasks run in private subnets, and the load-balancer target groups use the `ip` target type, which Fargate requires.

## Data stores
Curio uses more than one database, each chosen for a specific access pattern. The reasoning is in `docs/adr/database_adr.md` and `docs/adr/lms_pivot_adr.md`, and every table and column is in `docs/schema.md`. In short:
- **Aurora PostgreSQL:** users, groups and group members, enrollments, assignments, submissions, grades.
- **DynamoDB:** the course catalog read by course id and by category, and per-learner lesson progress.
- **OpenSearch:** course keyword search, kept in sync from DynamoDB by a stream and a Lambda.
- **S3 and CloudFront (OAC):** course content and submitted assignment files.
- **Cognito:** authentication at the public ALB, and roles (learner, instructor, manager, admin).

## The assignment flow
A manager or admin assigns a course to a person or to a group, with a due date. The app writes one enrollment per person in Aurora, all in one transaction, so a team is either fully assigned or not at all. Assigning the same course again updates the due date instead of adding a row. After the commit the app queues a notification for each new enrollment. The learner then sees the course under "My learning", works through the lessons, and the enrollment moves from `assigned` to `in_progress` to `completed`. Managers see completion and overdue counts per course or team. The step-by-step flows are in `docs/data-flows.md`.

## Supporting services
- **SQS, Lambda and EventBridge Scheduler:** assignment notifications and due-date reminders.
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
