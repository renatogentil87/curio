# Curio

A corporate learning management system (LMS) on AWS. I built it to practice solutions architecture and DevOps end to end: infrastructure as code, containerized services, a managed relational database, and a deployment pipeline that promotes changes across dev, stage, and prod.

![Curio architecture](docs/images/curio-architecture.jpg)


> **Status:** in progress. The delivery pipeline and the dev network are in place. Application tiers and data stores are being built one milestone at a time. See `docs/architecture.md` and `ROADMAP.md`.

## What Curio does
A company uses Curio to train its own employees. Administrators and managers assign courses to people or teams with due dates. Learners see what is assigned to them, work through the lessons, and submit assignments. Instructors build courses and grade submissions. Managers see who has completed what and what is overdue. Everyone signs in, and their role (learner, instructor, manager, or admin) decides what they see. Courses are assigned, not bought, so there is no store or price. The decision is recorded in `docs/adr/lms_pivot_adr.md`.

## Architecture (3-tier)

```mermaid
flowchart TB
    User([Learner / Instructor])

    subgraph Edge[Edge]
        R53[Route 53 + ACM]
        CF[CloudFront + WAF]
    end

    subgraph AWS[AWS account - one per environment]
        subgraph Public[Public subnets]
            ALBpub[Public ALB]
        end
        subgraph PrivApp[Private subnets - app]
            Web[Web tier\nFastAPI + Jinja2\nECS Fargate]
            ALBint[Internal ALB]
            API[App tier\nFastAPI REST API\nECS Fargate]
        end
        subgraph PrivData[Private subnets - data]
            Aurora[(Aurora PostgreSQL\nServerless v2, Multi-AZ)]
            OS[(OpenSearch)]
        end
    end

    subgraph Managed[AWS managed services]
        DDB[(DynamoDB\ncatalog, progress)]
        S3[(S3\ncourse content + uploads)]
        Cognito[Cognito\nauth + roles]
    end

    User --> R53 --> ALBpub --> Web
    User --> CF --> S3
    Web --> ALBint --> API
    API --> Aurora
    API --> OS
    API --> DDB
    API --> Cognito
    DDB -. Streams + Lambda .-> OS
```

Users reach the web tier through Route 53 and the public ALB, and fetch course
content through CloudFront. The web tier calls the API over an internal ALB. The
API reads and writes the right store for each job. The full data design is in
`docs/adr/database_adr.md`.

The stack is all Python (FastAPI for both the web and API tiers). The data layer uses the right store for each job: Aurora for users, groups, enrollments (assigned courses and due dates), assignments, submissions, and grades; DynamoDB for the course catalog and lesson progress; OpenSearch for course search; S3 and CloudFront for course content and uploads; Cognito for sign-in and roles. The reasoning is in `docs/adr/database_adr.md` and `docs/adr/lms_pivot_adr.md`, and every table is described in `docs/schema.md`.

## Tech stack
- **Language / framework:** Python, FastAPI, Jinja2
- **Containers:** Docker, Amazon ECS on Fargate, Amazon ECR
- **Data:** Aurora PostgreSQL Serverless v2, DynamoDB, OpenSearch
- **Infrastructure as code:** Terraform, with remote state in S3 and native S3 state locking
- **CI/CD:** AWS CodePipeline and CodeBuild running Terraform (plan, approve, apply)
- **Edge / security:** CloudFront with OAC, WAF, Secrets Manager, least-privilege IAM

## Repository layout
```
app/api/            FastAPI REST API (app tier)
app/web/            FastAPI + Jinja2 web tier
buildspec.yml       CodeBuild steps: validate, plan, apply (driven by ENV and MODE)
infra/bootstrap/    One-time foundation: OIDC provider, pipeline and deployer roles
infra/cicd/         CodePipeline, CodeBuild, and their roles
infra/global/       Org-wide governance (AWS Config rules, central alerting)
infra/modules/      Reusable Terraform modules (network, alb, ecs, database, cache, observability)
infra/envs/         Per-environment stacks (dev / stage / prod)
docs/               Architecture notes and ADRs
scripts/            Helper scripts
```

## Environments
Changes flow dev, then stage, then prod through the pipeline, with a manual approval step before prod. Each environment deploys into its own AWS account. The pipeline authenticates with a CodeBuild service role, which assumes a per-account deploy role to build resources in each environment.

## What this project shows
- **Solutions architecture:** a multi-tier design, picking the right data store for each job, assigning courses to whole teams in one transaction, and the cost and security trade-offs between environments.
- **DevOps:** Terraform with security scanning gates (checkov and trivy), a pipeline that plans before it applies and holds prod for approval, a guard that blocks accidental resource deletion, and runtime compliance alerting through AWS Config.

---
Built by Renato Gentil as a hands-on AWS solutions-architecture and DevOps portfolio project.
