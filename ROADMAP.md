# Curio Build Roadmap

I build this one milestone at a time. Each milestone is a working slice that I ship as a PR and promote dev → stage → prod. The point is not to finish a checklist. It is to build a real system and write down why I made each decision, which is the part that turns building into something worth showing.

## How to use this roadmap
- Build one milestone at a time. Don't start the next one until the current one is deployed to all three environments and its Prove-it checks pass.
- A milestone is done when it merges through the pipeline, applies to dev, stage, and prod (prod behind the approval gate), its Prove-it checks pass, the README is updated, and the milestone's ADRs are written under `docs/adr/`.
- Write the ADRs when you make the call, not afterwards. See `docs/adr/`.

## Status
| Milestone | Status | PR | ADRs |
|-----------|--------|----|------|
| M0 — Delivery spine | ☑ done | — | pipeline-auth, remote-state, env-model, repo-layout |
| M1 — Network foundation | ◐ in progress | — | NAT strategy, CIDR plan |
| M2 — 3-tier skeleton | ◐ in progress | — | Fargate vs EC2, ARM64/Graviton |
| M3 — Data tier | ◐ in progress | — | database_adr, dynamodb_adr |
| M4 — Auth | ☐ not started | — | — |
| M5 — Perf + decoupling | ☐ not started | — | — |
| M6 — Observability + security | ☐ not started | — | — |
| M7 — Resilience / DR (stretch) | ☐ not started | — | — |
| M8 — GenAI assistant (stretch) | ☐ not started | — | — |

(Mark ☐ → ◐ in progress → ☑ done, and fill in the PR link and ADR numbers.)

Status notes (set from the build so far — correct if wrong):
- **M1** is in progress: the dev VPC, subnets, and route tables are up; flow logs and the stage/prod VPCs are still to do.
- **M2** is in progress: the API tier runs on ECS Fargate (ARM64) behind an internal ALB in dev, serving `/health` and `/courses/{id}` (reads the real DynamoDB catalog). Still to do: the web tier + public ALB (HTTPS/ACM/Route 53), WAF on the public edge, and promotion to stage/prod.
- **M3** is in progress: Aurora (7 tables, migrated) and DynamoDB (catalog, cart, progress) are deployed in dev, and the catalog is seeded with sample courses. OpenSearch and the DynamoDB-stream-to-Lambda sync are not built yet, so M3 is not done.

---

## M0 — Delivery spine (walking skeleton)
**Goal:** the pipeline deploys a trivial resource to dev, with remote Terraform state, before any app exists.
**Build:** an S3 state backend with native locking; the CI/CD foundation (CodePipeline, CodeBuild, and the roles they use); a plan on PR and an apply on merge; the dev environment.
**Prove it:** a PR produces a plan, merging applies it to dev, and the build runs as the expected role. No long-lived AWS keys are stored anywhere.
**ADRs:** remote-state backend choice; pipeline authentication (the project started on GitHub OIDC and moved to CodePipeline with a CodeBuild service role, because the lab org blocks external OIDC federation); environment model (separate accounts vs Terraform workspaces); repository layout.

## M1 — Network foundation (per-env VPC)
**Goal:** each environment has its own VPC with public, private, and data subnets across 2 AZs.
**Build:** a reusable `network` module (VPC, subnets, route tables, IGW and NAT, flow logs); the `curio-<env>-*` naming convention and the tag schema (`Application`, `Environment`, `Owner`, `ManagedBy`).
**Prove it:** subnets land in the right AZs and tiers, private-subnet egress works through NAT, and flow logs are recording.
**ADRs:** NAT strategy (single vs per-AZ, and the availability-against-cost trade-off); CIDR plan per environment.

## M2 — 3-tier skeleton (web + API on ECS behind ALBs)
**Goal:** a minimal FastAPI web tier and FastAPI API tier run on ECS Fargate, a public ALB in front of the web tier and an internal ALB in front of the API, promoted dev → stage → prod.
**Build:** ECR repos; a minimal web page that calls the API; an API with `/health` and one real endpoint; Dockerfiles; an ECS cluster, task definitions, and services; target groups of type `ip`; security-group references between tiers; an ACM certificate and a Route 53 record.
**Prove it:** curl the public ALB, the page renders and calls the API, target groups are healthy, and the prod apply waits for manual approval.
**ADRs:** Fargate vs EC2 launch type; deployment strategy (rolling vs blue/green); public ALB vs CloudFront in front of the web tier.

## M3 — Data tier (Aurora, DynamoDB, OpenSearch)
**Goal:** the API persists to the right store for each job, and database credentials live in Secrets Manager.
**Build:** Aurora PostgreSQL Serverless v2 in private subnets for users, orders, order items, enrollments, assignments, submissions, and grades; DynamoDB for the course catalog, the cart, and lesson progress; OpenSearch for course search, kept in sync from DynamoDB by a stream and a Lambda; Secrets Manager for the Aurora credentials; schema and migrations. The full data-store reasoning is in `docs/adr/database_adr.md`.
**Prove it:** the API reads and writes each store, a checkout writes an order and creates the enrollments in one transaction, a search returns ranked results, and no credentials sit in code or plain env vars.
**ADRs:** the polyglot data-store decisions (see `database_adr.md`); Serverless v2 vs provisioned; migration tooling; secret rotation.

## M4 — Auth (Cognito)
**Goal:** users sign in with a role, and the role decides what they can do.
**Build:** a Cognito user pool with groups for student, instructor, and admin; the web login flow; the API validating the JWT and checking the group; buying a course requires a signed-in user.
**Prove it:** a signed-out visitor can browse and search but not buy, a student can buy and enroll, an instructor can create a course, and an admin can manage everything. A protected endpoint rejects a request with no token.
**ADRs:** Cognito vs self-managed auth; roles in Cognito groups vs in the database; token validation at the API vs at the ALB.

## M5 — Performance + decoupling (caching + async)
**Goal:** hot reads are cached and post-purchase work is asynchronous.
**Build:** a cache in front of the catalog reads; checkout publishes to SQS after the order commits; a Lambda worker handles post-purchase work such as notifications and progress setup; a dead-letter queue for failures.
**Prove it:** cache hits and misses are observable, checkout returns quickly while the follow-up work runs in the background, the queue drains, and a forced failure lands in the DLQ.
**ADRs:** cache strategy; SQS vs EventBridge; worker idempotency.

## M6 — Observability + security hardening
**Goal:** I can see the system end to end and it is hardened.
**Build:** CloudWatch dashboards and alarms; X-Ray or ADOT tracing; structured logs; WAF on the public edge; least-privilege ECS task roles; GuardDuty; secret rotation.
**Prove it:** one trace spans web to API to database, an induced error fires an alarm, WAF blocks a test request, and the task roles are demonstrably least-privilege.
**ADRs:** tracing approach; alarm and SLO thresholds; WAF managed rule set.

## M7 — Resilience / DR (stretch)
**Goal:** a defensible HA posture and a DR story I have actually tested.
**Build:** Multi-AZ across the tiers; autoscaling for ECS and Aurora; a backup-and-restore or pilot-light runbook; a load test.
**Prove it:** losing an AZ does not drop service, the system scales under load, and the RTO and RPO are documented with a restore that has really been run.
**ADRs:** DR pattern (backup-restore vs pilot-light vs warm standby) and its cost trade-off.

---

## M8 — GenAI assistant (stretch, after the app is fully running)

**Goal:** an "Ask Curio" assistant that answers student questions from the actual course content, helps with challenges, and answers catalog questions, grounded in Curio's own material rather than making things up.

**Build:** a retrieval-augmented generation (RAG) pipeline. Course content from S3 is chunked and turned into embeddings with a Bedrock embeddings model, and the vectors are stored in a vector store. At question time the app embeds the question, retrieves the nearest content chunks, and passes them with the question to a Bedrock text model to write a grounded answer. The app tier orchestrates the whole flow and enforces access (a student only gets answers from courses they can see). Add guardrails (input/output filtering) and cite the source chunks in the answer.

**Vector-store options (decide in an ADR):**
- Amazon Bedrock Knowledge Bases: managed RAG. Point it at the S3 content bucket; it handles chunking, embeddings, the vector store, and retrieval. Less to build and operate.
- OpenSearch k-NN index: add a vector index to the OpenSearch cluster already used for keyword search. More control over chunking and retrieval, more to operate.

**Prove it:** a student asks a question and gets an answer grounded in real course content with citations; an out-of-scope question is declined rather than hallucinated; a student cannot get answers from a course they are not enrolled in; cost and latency per question are measured.

**ADRs:** vector store choice (Bedrock Knowledge Bases vs OpenSearch k-NN); which Bedrock models (embeddings + text); chunking strategy; guardrails and prompt-injection handling; how retrieval respects enrollment/authorization; cost controls.

**Note:** this layers on top of a working app (M2 onward) and is a cost-bearing stretch. It is built entirely from public AWS RAG patterns; it is not modeled on any customer's design.

## Feature backlog

The milestones above are the build spine (how the system gets built, in learning
order). This is the product view: what a user can actually do. A feature cuts across
milestones, so each one names the milestone that delivers it and the stores it
touches. Priority is P0 (core marketplace path, the app is not an LMS without it),
P1 (important, build soon after), P2 (nice to have / stretch).

Mark each feature ☐ / ◐ / ☑ as it ships.

### Discovery
| ID | Feature | Pri | Milestone | Stores | Status |
|----|---------|-----|-----------|--------|--------|
| F1 | Browse catalog (list, by category) | P0 | M2/M3 | DynamoDB | ◐ |
| F2 | Keyword search | P1 | M3 | OpenSearch | ☐ |
| F3 | Course detail page + free preview lesson | P0 | M2/M3 | DynamoDB, S3/CloudFront | ☐ |

### Commerce
| ID | Feature | Pri | Milestone | Stores | Status |
|----|---------|-----|-----------|--------|--------|
| F4 | Cart (add/remove, auto-expire) | P0 | M2/M3 | DynamoDB (TTL) | ☐ |
| F5 | Checkout → order + enrollment (one transaction) | P0 | M3 | Aurora | ☐ |
| F6 | My courses / enrollments list | P0 | M3 | Aurora | ☐ |

### Identity
| ID | Feature | Pri | Milestone | Stores | Status |
|----|---------|-----|-----------|--------|--------|
| F7 | Sign up / sign in | P0 | M4 | Cognito | ☐ |
| F8 | Role-based access (student / instructor / admin) | P0 | M4 | Cognito, Aurora | ☐ |

### Learning
| ID | Feature | Pri | Milestone | Stores | Status |
|----|---------|-----|-----------|--------|--------|
| F9 | Lesson player + per-lesson progress | P1 | M2/M3 | DynamoDB | ☐ |
| F10 | Mark course complete | P1 | M3 | Aurora (enrollments) | ☐ |
| F11 | Submit assignment | P2 | M3 | S3, Aurora | ☐ |
| F12 | Grade a submission (instructor) | P2 | M3 | Aurora | ☐ |

### Instructor / Admin
| ID | Feature | Pri | Milestone | Stores | Status |
|----|---------|-----|-----------|--------|--------|
| F13 | Create / edit a course (syncs to search) | P1 | M4 | DynamoDB → Stream → OpenSearch | ☐ |
| F14 | Admin: manage users and courses | P2 | M4 | Aurora, DynamoDB | ☐ |

### Intelligence (stretch)
| ID | Feature | Pri | Milestone | Stores | Status |
|----|---------|-----|-----------|--------|--------|
| F15 | Ask Curio assistant (answers, challenges, catalog Q&A) | P2 | M8 | Bedrock, vector store | ☐ |

**Suggested first slice (the demoable path):** F1 → F3 → F4 → F5 → F6. That is browse
a course, see its detail, add to cart, buy it, and see it in "my courses" — the whole
marketplace loop, before auth or search. F7/F8 (login) come right after so a purchase
is tied to a real user.

## Delivery-pipeline hardening (backlog)

Improvements to the CI/CD spine (M0), found while building. These are about *how*
the pipeline works, not about app features. Each is ADR-worthy.

| ID | Improvement | Why | Status |
|----|-------------|-----|--------|
| D1 | Post the Terraform plan onto the PR as a merge gate | Today the plan runs in CodeBuild *after* merge, so you review the diff but not the plan. Plan-on-PR means you see exactly what will change before merging — "plan on PR, apply on merge". | ☐ |
| D2 | Pipeline builds and pushes the container image | Today CodeBuild only runs Terraform; the image is built and pushed by hand, and the task-def image tag is bumped manually (two commits, the SHA chicken-and-egg). A CodeBuild image stage would build, tag by commit SHA, push to ECR, and set the task-def image automatically — a plain `git push` of code would ship it. | ☐ |

Notes:
- D2 removes the manual rebuild/tag/push/bump loop and the `[allow-destroy]` dance for routine image bumps.
- Consider also exempting `aws_ecs_task_definition` replacements from the destroy guard (they are always safe) while still catching real destroys (databases, buckets).

## Cross-cutting conventions
- Every milestone is a PR that flows dev → stage → prod through the pipeline, with prod gated.
- Naming: `curio-<env>-<purpose>`, for example `curio-dev-vpc`.
- Tags on everything: `Application=curio`, `Environment=<env>`, `Owner=rrdog`, `ManagedBy=terraform`.
- One ADR per decision, recorded when the decision is made and linked from the status table.
