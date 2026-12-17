# Curio Build Roadmap

I build this one milestone at a time. Each milestone is a working slice that I ship as a PR and promote dev → stage → prod. The point is not to finish a checklist. It is to build a real system and write down why I made each decision, which is the part that turns building into something worth showing.

**What Curio is:** a corporate learning management system (LMS). A company uses it to train its own employees: administrators and managers assign courses with due dates, learners work through the courses assigned to them, instructors build courses and grade assignments, and managers see completion reports. There is no store, cart or price: courses are assigned, not bought. It is a generic design built from public AWS patterns, not a copy of any real company's internal system.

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
| M4 — Auth | ◐ in progress | — | — |
| M5 — Perf + decoupling | ☐ not started | — | — |
| M6 — Observability + security | ◐ in progress | #84, #100 | — |
| M7 — Resilience / DR (stretch) | ☐ not started | — | — |
| M8 — GenAI assistant (stretch) | ☐ not started | — | — |

(Mark ☐ → ◐ in progress → ☑ done, and fill in the PR link and ADR numbers.)

Status notes (set from the build so far — correct if wrong):
- **Stage** was deployed on 2026-12-17: network, data stores, ECR, Cognito, public ALB, ECS web and API, certificate and DNS. It is not in the app pipeline yet, so images reach it by hand.
- **M6** is in progress: a CloudWatch dashboard and alarms with SNS email notification in dev (web 5XX rate, ECS tasks missing, sign-in errors, p90 latency, no healthy targets).
- **M4** is in progress: in dev, the public ALB signs users in with Cognito (8-hour session, sign-out at `/logout`), and the web service and the API both verify the ALB-signed identity. Roles and stage/prod are still to do.
- **M1** is in progress: the dev VPC, subnets, and route tables are up; flow logs and the stage/prod VPCs are still to do.
- **M2** is in progress: in dev, the web tier (public ALB with HTTPS, ACM and Route 53) and the API tier (internal ALB) run on ECS Fargate (ARM64). Search by category and course pages work end to end. Public ingress is limited to an allowlist until Cognito is in place. Still to do: WAF on the public edge, and promotion to stage/prod.
- **M3** is in progress: Aurora (7 tables, migrated) and DynamoDB (catalog, cart, progress) are deployed in dev, and the catalog is seeded with sample courses. The LMS pivot removes `orders`, `order_items` and the cart (step 15). OpenSearch and the DynamoDB-stream-to-Lambda sync are not built yet, so M3 is not done.

## Build path (step by step)

This is the order I build things in. Each step is small enough to be one or two PRs.
Milestones (M0 to M8) group the steps; the milestone sections further down hold the
goals, proof checks and ADRs for each group.

Mark each step ☐ → ◐ → ☑ as it ships.

Two rules apply to every step:
- After each block, promote it to stage and then prod. A block is done only when all
  three environments pass.
- A new AWS service means new `deployer_perms` in `infra/bootstrap` first (grant then
  use). The "Expect" lines list what each step will need.

### Block A: Foundations (M0, M1)
1. ☑ Pipeline, remote state, accounts, spoke deployer roles.
2. ☑ Dev network: VPC, subnets in 2 AZs, VPC endpoints, no NAT.
3. ◐ Global stack in the pipeline (Deploy-Global, own CodeBuild role, manual approval).
   Done when the pipeline creates the hosted zone. Plan: `GLOBAL-PIPELINE-PLAN.md`.

### Block B: Data and API (M3 part, M2 part)
4. ☑ Aurora Serverless v2 and the Alembic schema (7 tables).
5. ☑ DynamoDB tables (catalog, cart, progress) and the catalog seed.
6. ☑ S3 content bucket.
7. ☑ API on ECS behind the internal ALB: `/health` and `/courses/{id}`.
8. ☑ API `GET /courses?category=` (Query on the category GSI) and the web search and
   course pages.

### Block C: Public edge and web tier (M2)
9. ☑ Route 53: the `curio.rrdog.people.aws.dev` zone in the central account, managed by
   `infra/global`.
10. ☑ ACM certificate for `dev.curio...` in ca-central-1 (dev account), DNS-validated
    in the central zone by `infra/global`.
11. ☑ Public ALB: HTTPS 443, 80 redirects to 443, alias record, tag `WAFRequired=true`.
    Ingress limited to an allowlist (AppSec ticket V2494136982) until step 17.
12. ☐ WAF web ACL with AWS managed rule groups, attached to the public ALB. Scope the
    org Config rule by tag.
    Expect: `wafv2:*`.
13. ☑ Web tier: FastAPI + Jinja2 app on ECS behind the public ALB, calling the API
    through the internal ALB.
14. ☐ Pipeline D2: CodeBuild builds and pushes both images.

### Block D: Identity and assigned learning (M3, M4)
Curio is a corporate LMS: courses are assigned to learners with due dates, not bought.
15. ☐ LMS cleanup: remove what only the marketplace needed. Four small PRs, in this
    order, each with its own plan summary:
    1. **Schema migration (Alembic, run by hand like the first one).** A new revision
       on top of `39da7426e944` that, inside one migration:
       - drops the `enrollments.order_id` column first, because it is a foreign key to
         `orders` and blocks dropping that table;
       - drops `order_items`, then `orders` (children before parents);
       - adds the LMS columns to `enrollments`: `assigned_by` (FK `users.user_id`,
         nullable for self-enrolment later), `assigned_at`, `due_date` (nullable),
         `completed_at`, and changes the `status` default from `active` to `assigned`
         (values: `assigned`, `in_progress`, `completed`);
       - creates `groups` (`group_id`, `name`) and `group_members` (`group_id`,
         `user_id`, primary key on both) for assigning a course to a team;
       - keeps `uq_enrollment_user_course`: it is what makes re-assigning a course an
         update of the due date instead of a duplicate row;
       - writes a working `downgrade()` that recreates `orders` and `order_items`, so
         the migration can be rolled back.
       Check with `alembic upgrade head`, then `\d enrollments` in psql. `assignments`
       already has `due_date`, so it needs no change.
    2. **Catalog without prices.** Remove `price` from `app/api/seed/catalog-seed.json`
       and re-run `load_catalog.py`. `put_item` replaces the whole item, so the
       attribute disappears from DynamoDB without a separate update. The API returns
       items as stored, so no API code change is needed. Check with a
       `get-item` on `c-net-101`: no `price`.
    3. **Cart table removal (Terraform).** Delete `aws_dynamodb_table.cart` and its
       outputs from `modules/dynamodb`. The module is used by dev and stage, so the
       plan destroys `dev-cart` and `stage-cart`: write that in the plan summary and
       use `[allow-destroy]`. Nothing reads the table today, so no task role or app
       change is needed. PITR is on for the cart table, so DynamoDB automatically creates a
       `SYSTEM` backup when the table is deleted and keeps it for 35 days, which is
       enough to restore it if the removal turns out to be a mistake.
    4. **Docs.** `docs/data-flows.md` describes the LMS flows (done with the pivot),
       and the LMS pivot ADR records the decision, with the marketplace as the
       rejected alternative. `users.role` comment changes from `student` to the four
       LMS roles.
    Done when: no `orders`, `order_items` or cart table exist in dev or stage,
    `enrollments` has `due_date` and `assigned_by`, and no page or API response
    contains a price.
16. ☐ Lesson content (access pattern 3): S3 module outputs, `s3:GetObject` on
    `<bucket>/courses/*` for the API task role, `CONTENT_BUCKET` env var, an API
    lesson route that reads `content_key` from the DynamoDB item (never the request),
    and a web lesson page with sanitized markdown. Preview lessons only until step 19.
17. ☐ Cognito: user pool, app client, domain, groups `learner` / `instructor` /
    `manager` / `admin`. ALB listener `authenticate-cognito` then `forward`; ALB SG
    egress 443 to reach Cognito. This is the lasting fix for the AppSec ticket; widen
    ALB ingress only in this change.
    Expect: `cognito-idp:*`. ADR: Cognito vs self-managed; later, federating to a
    corporate SAML/OIDC identity provider.
18. ☐ Who am I: the API reads the signed-in user from the ALB-forwarded identity
    (verify the ALB's signed `x-amzn-oidc-data` header against the ALB public key, do
    not just trust it) and maps groups to roles. With no NAT, fetching keys needs a
    path out or an endpoint (verify). ADR: identity at the ALB vs JWT validation in the
    API.
19. ☐ My learning: `GET /me/enrollments` from Aurora (assigned courses, status, due
    date, overdue first), and a home page for the signed-in learner.
    Expect:
    - psycopg in the API;
    - a Secrets Manager interface endpoint (not in the current endpoint list);
    - `secretsmanager:GetSecretValue` on the Aurora secret for the task role;
    - an Aurora SG rule allowing the API task SG;
    - an Alembic migration adding `assigned_by`, `assigned_at`, `due_date`, `status`,
      `completed_at` to `enrollments`.
20. ☐ Assign a course: `POST /enrollments` (manager or admin only) with a due date, to
    one user or a group (`groups`, `group_members`). Assigning the same course twice
    updates the due date instead of duplicating.

### Block E: Learning, assessment and reporting (M3)
21. ☐ CloudFront with OAC in front of the content bucket (certificate in us-east-1).
    Lesson videos use signed URLs the API issues only to users enrolled in the course,
    with the signing key in Secrets Manager.
    Expect: `cloudfront:*`. ADR: signed URLs vs signed cookies.
22. ☐ Progress and completion: `PUT /progress` writes the progress table, `GET` returns
    percent complete, and finishing the last lesson sets `enrollments.status =
    completed` and `completed_at`.
23. ☐ Assignments: learners submit work (S3 presigned PUT plus a `submissions` row)
    before the assignment's `due_date`; late submissions are flagged, not blocked.
24. ☐ Gradebook (instructor only): submissions and grades per course, and grading a
    submission writes `grades`.
25. ☐ Completion report (manager or admin): per course or team, counts of assigned,
    in progress, completed and overdue, with drill-down to people. Read-only SQL.
26. ☐ Instructor: create and edit a course, written to the catalog. Content uploads
    through an S3 presigned PUT.
    Expect: task role `PutItem` on the catalog and `s3:PutObject` on `courses/*`.

### Block F: Search and async (rest of M3, M5)
27. ☐ Search: OpenSearch, a Lambda on the catalog stream that indexes courses, and
    `GET /search`. ADR: VPC domain vs Serverless.
28. ☐ Notifications: assigning a course publishes to SQS, and a Lambda worker sends the
    learner a notice; EventBridge Scheduler sends due-date reminders. DLQ for failures.
    Expect: an SQS interface endpoint.
29. ☐ A cache in front of catalog reads.

### Block G: Operate (M6, M7)
30. ☐ Flow logs, dashboards, alarms, tracing, GuardDuty, secret rotation.
31. ☐ Autoscaling, a load test, and a DR runbook with a restore I have actually run.

### Block H: AI (M8)
32. ☐ Ask Curio: a Bedrock Knowledge Base on course content in S3, `POST /ask`
    filtered by enrollment, guardrails, citations.
    Expect: Bedrock runtime interface endpoints and `bedrock:*`.

### Block I: Log analytics (M6)
Goal: application logs flow from CloudWatch Logs through Kinesis into OpenSearch, where
I can search them, parse fields, and watch errors in near real time.

Flow: CloudWatch Logs subscription filter → (Kinesis Data Streams) → Data Firehose →
OpenSearch, with failed records backed up to S3.

33. ☐ Structured logs first: the API and web apps log one JSON object per line
    (timestamp, level, path, status, latency_ms, request_id). Parsing in OpenSearch is
    then field mapping, not regex.
34. ☐ Decide the shape (ADR):
    - Subscription filter straight to Firehose, or through Kinesis Data Streams first.
      The stream adds replay and lets a second consumer (for example an alerting
      Lambda) read the same records, at a cost per shard-hour.
    - A separate OpenSearch domain for logs, or share the search domain from step 27.
      Logs and search need different retention, scaling and access, which argues for
      separate.
    - Per environment, or one central log account that every spoke sends to through a
      cross-account CloudWatch Logs destination.
35. ☐ OpenSearch for logs: a domain in the private subnets (or a Serverless
    time-series collection), encryption at rest and in transit, fine-grained access
    control, and an index lifecycle (ISM) policy that deletes old indexes.
    Expect: `es:*` (or `aoss:*`) in `deployer_perms`, and checkov findings to fix.
    This is the most expensive item so far: start with the smallest size and short
    retention.
36. ☐ Firehose delivery stream to OpenSearch, with S3 backup for failed documents.
    Subscription data arrives gzip-compressed, with many log events packed into one
    record, and OpenSearch rejects it as-is. Firehose has CloudWatch Logs decompression
    and message extraction; whether that alone works for the OpenSearch destination
    needs checking (verify). The known working pattern is a Lambda transform that
    decompresses and emits one document per log event.
    Expect: `firehose:*` and `lambda:*` (and `kinesis:*` if using a stream), plus IAM
    roles for Firehose (write OpenSearch and S3, invoke the Lambda) and for CloudWatch
    Logs (put records into Firehose or the stream).
37. ☐ Subscription filters on `/ecs/<env>-curio-api` and `/ecs/<env>-curio-web`.
    Done when a request to the site shows up as a document in OpenSearch within about a
    minute.
38. ☐ OpenSearch Dashboards: an index pattern, a saved search for 5xx responses, a
    dashboard of errors and latency by endpoint, and an alert on error rate. The domain
    is private and there is no bastion, so decide how I reach Dashboards (Cognito
    authentication, or a port-forward through SSM). ADR.

### Anytime track
- D1: Terraform plan on the PR as a merge gate.
- D3: Smoke test after each deploy, gating Prod on Stage's result (see the pipeline backlog).
- Remove the bastion SG from `allowed_security_group_ids` in `envs/dev/main.tf`.
- Fix the DynamoDB tag typos.
- Branch protection on `main`, and `CODEOWNERS` for `infra/global`, `infra/bootstrap`,
  `infra/cicd`.

### Note on the no-NAT design
Private tasks reach AWS only through VPC endpoints. Steps 18 (identity keys), 19
(Secrets Manager), 28 (SQS) and 32 (Bedrock) each need a new interface endpoint or a
path out, at roughly $7-8 a month per AZ per endpoint. At some point, compare that
cost against a NAT gateway and record the decision in an ADR.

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
**Build:** Aurora PostgreSQL Serverless v2 in private subnets for users, enrollments (assigned course, due date, status), groups, assignments, submissions, and grades; DynamoDB for the course catalog and lesson progress; OpenSearch for course search, kept in sync from DynamoDB by a stream and a Lambda; Secrets Manager for the Aurora credentials; schema and migrations. The original data-store reasoning is in `docs/adr/database_adr.md`; its purchase flow is superseded by the LMS pivot ADR.
**Prove it:** the API reads and writes each store, assigning a course to a group creates one enrollment per member with the due date, a search returns ranked results, and no credentials sit in code or plain env vars.
**ADRs:** the polyglot data-store decisions (see `database_adr.md`); the LMS pivot (assigned learning instead of a marketplace, dropping orders and the cart); Serverless v2 vs provisioned; migration tooling; secret rotation.

## M4 — Auth (Cognito)
**Goal:** every request is authenticated, and the user's role decides what they can do.
**Build:** a Cognito user pool with groups for learner, instructor, manager, and admin; authentication at the public ALB; the API reading the verified identity and checking the group; every page except `/health` requires sign-in.
**Prove it:** a signed-out visitor is sent to sign in; a learner sees only the courses assigned to them; a manager can assign a course and see their team's completion; an instructor can grade; an admin can manage everything. A protected API route rejects a request with no verified identity.
**ADRs:** Cognito vs self-managed auth; federating to a corporate identity provider later; roles in Cognito groups vs in the database; identity verified at the ALB vs JWT validation in the API.

## M5 — Performance + decoupling (caching + async)
**Goal:** hot reads are cached and follow-up work is asynchronous.
**Build:** a cache in front of the catalog reads; assigning a course publishes to SQS after the enrollment commits; a Lambda worker sends the learner a notification; EventBridge Scheduler sends due-date reminders; a dead-letter queue for failures.
**Prove it:** cache hits and misses are observable, assigning a course returns quickly while the notification is sent in the background, the queue drains, and a forced failure lands in the DLQ.
**ADRs:** cache strategy; SQS vs EventBridge; worker idempotency (a retried message must not notify twice).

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

**Goal:** an "Ask Curio" assistant that answers learner questions from the actual course content, helps with challenges, and answers catalog questions, grounded in Curio's own material rather than making things up.

**Build:** a retrieval-augmented generation (RAG) pipeline. Course content from S3 is chunked and turned into embeddings with a Bedrock embeddings model, and the vectors are stored in a vector store. At question time the app embeds the question, retrieves the nearest content chunks, and passes them with the question to a Bedrock text model to write a grounded answer. The app tier orchestrates the whole flow and enforces access (a learner only gets answers from courses they are enrolled in). Add guardrails (input/output filtering) and cite the source chunks in the answer.

**Vector-store options (decide in an ADR):**
- Amazon Bedrock Knowledge Bases: managed RAG. Point it at the S3 content bucket; it handles chunking, embeddings, the vector store, and retrieval. Less to build and operate.
- OpenSearch k-NN index: add a vector index to the OpenSearch cluster already used for keyword search. More control over chunking and retrieval, more to operate.

**Prove it:** a learner asks a question and gets an answer grounded in real course content with citations; an out-of-scope question is declined rather than hallucinated; a learner cannot get answers from a course they are not enrolled in; cost and latency per question are measured.

**ADRs:** vector store choice (Bedrock Knowledge Bases vs OpenSearch k-NN); which Bedrock models (embeddings + text); chunking strategy; guardrails and prompt-injection handling; how retrieval respects enrollment/authorization; cost controls.

**Note:** this layers on top of a working app (M2 onward) and is a cost-bearing stretch. It is built entirely from public AWS RAG patterns; it is not modeled on any customer's design.

## Feature backlog

The build path above is how the system gets built. This is the product view: what each
kind of user can do, and which build steps deliver it. Priority is P0 (core LMS path),
P1 (important, soon after), P2 (stretch).

Mark each feature ☐ / ◐ / ☑ as it ships.

| ID | Feature | Who | What they can do | Pri | Stores | Build steps | Status |
|----|---------|-----|------------------|-----|--------|-------------|--------|
| F1 | Browse the catalog | Everyone signed in | See courses, filter by category, open a course | P0 | DynamoDB | 7, 8, 13 | ◐ |
| F2 | Sign in and roles | Everyone | Sign in; the role (learner, instructor, manager, admin) decides what they see | P0 | Cognito | 17, 18 | ☐ |
| F3 | My learning | Learner | See the courses assigned to me, with status and due date, overdue first | P0 | Aurora | 19 | ☐ |
| F4 | Assign a course | Manager, admin | Assign a course to a person or a group, with a due date | P0 | Aurora | 20 | ☐ |
| F5 | Lessons | Learner | Read and watch lessons of assigned courses; preview lessons for anyone | P0 | S3, CloudFront | 16, 21 | ☐ |
| F6 | Progress and completion | Learner | Progress per lesson, percent complete; finishing the last lesson completes the course | P0 | DynamoDB, Aurora | 22 | ☐ |
| F7 | Assignments with due dates | Learner | Submit an assignment before its due date; late work is flagged | P1 | S3, Aurora | 23 | ☐ |
| F8 | Gradebook | Instructor | See submissions per course and grade them | P1 | Aurora | 24 | ☐ |
| F9 | Completion report | Manager, admin | Per course or team: assigned, in progress, completed, overdue | P1 | Aurora | 25 | ☐ |
| F10 | Create and edit a course | Instructor | Build a course and upload its content | P1 | DynamoDB, S3 | 26 | ☐ |
| F11 | Notifications and reminders | Learner | Told when a course is assigned and reminded before the due date | P2 | SQS, EventBridge | 28 | ☐ |
| F12 | Search | Everyone signed in | Keyword search across courses | P2 | OpenSearch | 27 | ☐ |
| F13 | Ask Curio assistant | Learner | Ask about course content; answers come only from courses I am enrolled in | P2 | Bedrock, vector store | 32 | ☐ |

**First demoable slice:** F2 → F4 → F3 → F5 → F6. An admin signs in and assigns a course
to a learner with a due date; the learner signs in, sees it under "My learning", works
through the lessons, and it shows as completed.

## Delivery-pipeline hardening (backlog)

Improvements to the CI/CD spine (M0), found while building. These are about *how*
the pipeline works, not about app features. Each is ADR-worthy.

| ID | Improvement | Why | Status |
|----|-------------|-----|--------|
| D1 | Post the Terraform plan onto the PR as a merge gate | Today the plan runs in CodeBuild *after* merge, so you review the diff but not the plan. Plan-on-PR means you see exactly what will change before merging — "plan on PR, apply on merge". | ☐ |
| D2 | Pipeline builds and pushes the container image | Done: the `curio-app` pipeline tests, builds and deploys both images on merge (2026-12-13). Original reason: CodeBuild only ran Terraform; the image is built and pushed by hand, and the task-def image tag is bumped manually (two commits, the SHA chicken-and-egg). A CodeBuild image stage would build, tag by commit SHA, push to ECR, and set the task-def image automatically — a plain `git push` of code would ship it. | ☑ |
| D3 | Smoke test after each deploy, as a gate | Today nothing tests the system between stages, so Stage is only a second deploy. A `MODE=smoke` CodeBuild action after each Apply checks the live site: `/health` returns 200 and a category search returns results. Deploy-Prod (and its approval) only starts if Stage's smoke test passes. This is what turns Stage into a rehearsal for Prod. Partly done: the app pipeline runs a smoke test after Deploy-Dev, but it only reaches public pages, because catalog pages need sign-in (see incident-action-item-2). | ◐ |

Notes:
- D2 removes the manual rebuild/tag/push/bump loop and the `[allow-destroy]` dance for routine image bumps.
- Consider also exempting `aws_ecs_task_definition` replacements from the destroy guard (they are always safe) while still catching real destroys (databases, buckets).
- D3 details:
  - Run it after Deploy-Dev Apply and after Deploy-Stage Apply. After Prod it becomes a post-deploy check that alerts rather than gates.
  - Checks, from outside the VPC against the public URL: `GET /health` is 200, and `GET /courses?category=Networking` returns a page with at least one course. Retry for about 2 minutes, because new tasks take time to pass ALB health checks.
  - Keep the checks read-only. They must never write data in Prod.
  - The script lives in the repo (for example `scripts/smoke-test.sh`) so it changes through PRs like everything else.
  - Pair it with a rule: no manual changes in Stage or Prod. Stage proves only what the pipeline put there.
  - Expect: the action needs no AWS permissions beyond CodeBuild logs, because it only makes HTTPS calls.
  - ADR: what a smoke test checks and what it deliberately does not.

## Incident action items

Open action items from RCAs (`curio-app/RCAs/`). Each RCA keeps about five open items so they get done. Finished items stay in the RCA's Completed table and are not repeated here.

| ID | Action | From | Owner | Type | Status |
|----|--------|------|-------|------|--------|
| incident-action-item-1 | Alarms for the web tier, API, ECS, pipeline and data stores, notifying the platform team (9 alarms, curio-infra #86) | RCA-1020 AI-1 | Platform team | Detect | ◐ 5 of 9 |
| incident-action-item-2 | Safer deploys: a signed-in smoke test that loads a catalog page after each deploy, then canary or linear rollout that rolls back automatically on the incident-action-item-1 alarms | RCA-1020 AI-2 | Platform team | Prevent | ☐ |
| incident-action-item-3 | Runbook for "web returns 503": roll back to the previous images first, saved Logs Insights queries for the API's identity failures, working read-only log access, web logs kept 30 days like the API's | RCA-1020 AI-3 | Platform team | Recover | ☐ |
| incident-action-item-4 | Confirm why `x-amzn-oidc-data` didn't arrive across the internal load balancer (AWS Support case or an echo-target experiment), then write the ADR on passing identity to the API | RCA-1020 AI-4 | Platform team and app team | Learn | ☐ |
| incident-action-item-5 | Ship new request checks in report-only mode first: log failures without rejecting, then enforce | RCA-1020 AI-5 | App team | Prevent | ☐ |

Notes:
- When an item is done, mark it ☑ here and move it to the Completed table in its RCA.
- incident-action-item-1 and the alarm half of step 30 (Block G) are the same work.
- incident-action-item-2's signed-in smoke test needs a test user and a way to sign in without a browser. Decide where its credentials live (Secrets Manager) before building it.

## Cross-cutting conventions
- Every milestone is a PR that flows dev → stage → prod through the pipeline, with prod gated.
- Naming: `curio-<env>-<purpose>`, for example `curio-dev-vpc`.
- Tags on everything: `Application=curio`, `Environment=<env>`, `Owner=rrdog`, `ManagedBy=terraform`.
- One ADR per decision, recorded when the decision is made and linked from the status table.
