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
6. ☑ S3 video bucket.
7. ☑ API on ECS behind the internal ALB: `/health` and `/courses/{id}`.
8. ☐ API `GET /courses` and `GET /courses?category=` (Query on the category GSI).
   Fix the seed `content_key` values to match the S3 objects here.
   Done when the list returns the 3 seeded courses.

### Block C: Public edge and web tier (M2)
9. ◐ Route 53: `curio.tools` zone, the imported parent zone, and the NS delegation.
   Done when `dig NS curio.tools.rrdog.people.aws.dev` returns the 4 name servers.
10. ☐ ACM certificate for `dev.curio.tools...` in ca-central-1 (dev account),
    DNS-validated in the central zone.
    Decision (ADR): who writes the validation record, the CodeBuild role or a scoped
    cross-account role.
    Expect: `acm:*` in `deployer_perms`.
11. ☐ Public ALB: HTTPS 443 with the certificate, 80 redirects to 443, alias record
    `dev.curio.tools...`, tag `WAFRequired=true`.
12. ☐ WAF web ACL with AWS managed rule groups, attached to the public ALB. Scope the
    org Config rule by tag.
    Expect: `wafv2:*`.
13. ☐ Web tier: FastAPI + Jinja2 app, ARM64 Dockerfile, ECR repo, ECS service and
    target group. `API_BASE_URL` passed as an env var. SG rule from the web task SG
    to the internal ALB SG on 80.
    Decide first whether `modules/ecs` can serve two services.
    Done when `https://dev.curio.tools...` shows the catalog from the API.
14. ☐ Pipeline D2: CodeBuild builds and pushes both images.

### Block D: Identity and commerce (M3, M4)
15. ☐ Cart: `GET`/`POST`/`DELETE /cart` on the DynamoDB cart table (TTL), and a cart
    page. Keyed by a session ID until step 17.
    Expect: task role Put, Delete and Query on the cart table ARN.
16. ☐ Cognito: user pool, app client, managed login, groups student / instructor /
    admin. Registration and sign-in in the web tier.
    Expect: `cognito-idp:*`. ADR: Cognito vs self-managed auth.
17. ☐ API auth: validate the JWT and read the groups. Cart keyed by the Cognito `sub`.
    With no NAT, the API cannot fetch the JWKS from the public Cognito endpoint.
    Options: a Cognito interface endpoint (verify PrivateLink support), validate in
    the web tier, or ALB authentication. ADR.
18. ☐ Checkout: one Aurora transaction writes `orders`, `order_items` and
    `enrollments`, then the cart is cleared.
    Expect:
    - psycopg in the API;
    - a Secrets Manager interface endpoint (not in the current endpoint list);
    - `secretsmanager:GetSecretValue` on the Aurora secret for the task role;
    - an Aurora SG rule allowing the API task SG.

    Done when a purchase creates the rows and empties the cart, and a forced failure
    rolls everything back.
19. ☐ My courses: `GET /me/enrollments` from Aurora, and a page.

### Block E: Learning and instructors (M3)
20. ☐ CloudFront with OAC in front of the video bucket (certificate in us-east-1).
    The free preview lesson uses a public URL. Paid lessons use signed URLs that the
    API issues only to enrolled users, with the signing key in Secrets Manager.
    Expect: `cloudfront:*`. ADR: signed URLs vs signed cookies.
21. ☐ Lesson player and progress: `PUT /progress` writes the progress table, `GET`
    returns the course's percent complete, and "mark complete" updates
    `enrollments.status`.
22. ☐ Instructor: create and edit a course (instructor group only), written to the
    catalog. Videos upload through an S3 presigned PUT.
    Expect: task role `PutItem` on the catalog and `s3:PutObject` on `courses/*`.

### Block F: Search and async (rest of M3, M5)
23. ☐ Search: OpenSearch, a Lambda on the catalog stream that indexes courses, and
    `GET /search`. ADR: VPC domain vs Serverless.
24. ☐ After checkout: SQS, a Lambda worker, and a DLQ.
    Expect: an SQS interface endpoint.
25. ☐ A cache in front of catalog reads.

### Block G: Operate (M6, M7)
26. ☐ Flow logs, dashboards, alarms, tracing, GuardDuty, secret rotation.
27. ☐ Autoscaling, a load test, and a DR runbook with a restore I have actually run.

### Block H: AI (M8)
28. ☐ Ask Curio: a Bedrock Knowledge Base on course content in S3, `POST /ask`
    filtered by enrollment, guardrails, citations.
    Expect: Bedrock runtime interface endpoints and `bedrock:*`.

### Block I: Log analytics (M6)
Goal: application logs flow from CloudWatch Logs through Kinesis into OpenSearch, where
I can search them, parse fields, and watch errors in near real time.

Flow: CloudWatch Logs subscription filter → (Kinesis Data Streams) → Data Firehose →
OpenSearch, with failed records backed up to S3.

29. ☐ Structured logs first: the API and web apps log one JSON object per line
    (timestamp, level, path, status, latency_ms, request_id). Parsing in OpenSearch is
    then field mapping, not regex.
30. ☐ Decide the shape (ADR):
    - Subscription filter straight to Firehose, or through Kinesis Data Streams first.
      The stream adds replay and lets a second consumer (for example an alerting
      Lambda) read the same records, at a cost per shard-hour.
    - A separate OpenSearch domain for logs, or share the search domain from step 23.
      Logs and search need different retention, scaling and access, which argues for
      separate.
    - Per environment, or one central log account that every spoke sends to through a
      cross-account CloudWatch Logs destination.
31. ☐ OpenSearch for logs: a domain in the private subnets (or a Serverless
    time-series collection), encryption at rest and in transit, fine-grained access
    control, and an index lifecycle (ISM) policy that deletes old indexes.
    Expect: `es:*` (or `aoss:*`) in `deployer_perms`, and checkov findings to fix.
    This is the most expensive item so far: start with the smallest size and short
    retention.
32. ☐ Firehose delivery stream to OpenSearch, with S3 backup for failed documents.
    Subscription data arrives gzip-compressed, with many log events packed into one
    record, and OpenSearch rejects it as-is. Firehose has CloudWatch Logs decompression
    and message extraction; whether that alone works for the OpenSearch destination
    needs checking (verify). The known working pattern is a Lambda transform that
    decompresses and emits one document per log event.
    Expect: `firehose:*` and `lambda:*` (and `kinesis:*` if using a stream), plus IAM
    roles for Firehose (write OpenSearch and S3, invoke the Lambda) and for CloudWatch
    Logs (put records into Firehose or the stream).
33. ☐ Subscription filters on `/ecs/<env>-curio-api` and `/ecs/<env>-curio-web`.
    Done when a request to the site shows up as a document in OpenSearch within about a
    minute.
34. ☐ OpenSearch Dashboards: an index pattern, a saved search for 5xx responses, a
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
Private tasks reach AWS only through VPC endpoints. Steps 17, 18, 24 and 28 each need
a new interface endpoint, at roughly $7-8 a month per AZ per endpoint. At some point,
compare that cost against a NAT gateway and record the decision in an ADR.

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

The build path above is how the system gets built. This is the product view: what a
user can actually do, and which build steps deliver it. Priority is P0 (core
marketplace path), P1 (important, soon after), P2 (stretch).

Mark each feature ☐ / ◐ / ☑ as it ships.

| ID | Feature | What a user can do | Pri | Stores | Build steps | Status |
|----|---------|--------------------|-----|--------|-------------|--------|
| F1 | Browse and course detail | See the catalog, filter by category, open a course | P0 | DynamoDB | 7, 8, 13 | ◐ |
| F2 | User registration | Sign up, sign in, get a role (student / instructor / admin) | P0 | Cognito | 16, 17 | ☐ |
| F3 | Cart | Add and remove courses; the cart expires on its own | P0 | DynamoDB (TTL) | 15, then 17 | ☐ |
| F4 | Purchase a course | Check out; an order and enrollments are written in one transaction | P0 | Aurora | 18 | ☐ |
| F5 | Purchased courses | See "My courses" | P0 | Aurora | 19 | ☐ |
| F6 | Watch lessons | Free preview for everyone, paid lessons only when enrolled | P1 | S3, CloudFront | 20 | ☐ |
| F7 | Course progression and status | Progress per lesson, percent complete, mark a course complete | P1 | DynamoDB, Aurora | 21 | ☐ |
| F8 | Instructor creates courses | Create and edit a course, upload lesson videos | P1 | DynamoDB, S3 | 22, then 23 | ☐ |
| F9 | Search | Keyword search across courses | P1 | OpenSearch | 23 | ☐ |
| F10 | Ask Curio AI assistant | Ask about course content and the catalog; answers come only from courses I can see | P2 | Bedrock, vector store | 28 | ☐ |
| F11 | Assignments and grading | Submit an assignment; the instructor grades it | P2 | S3, Aurora | after 22 (schema exists) | ☐ |
| F12 | Admin | Manage users and courses | P2 | Cognito, Aurora, DynamoDB | after 22 | ☐ |

**First demoable slice:** F1 → F3 → F2 → F4 → F5. Browse a course, add it to the cart,
sign in, buy it, and see it in "My courses".

## Delivery-pipeline hardening (backlog)

Improvements to the CI/CD spine (M0), found while building. These are about *how*
the pipeline works, not about app features. Each is ADR-worthy.

| ID | Improvement | Why | Status |
|----|-------------|-----|--------|
| D1 | Post the Terraform plan onto the PR as a merge gate | Today the plan runs in CodeBuild *after* merge, so you review the diff but not the plan. Plan-on-PR means you see exactly what will change before merging — "plan on PR, apply on merge". | ☐ |
| D2 | Pipeline builds and pushes the container image | Today CodeBuild only runs Terraform; the image is built and pushed by hand, and the task-def image tag is bumped manually (two commits, the SHA chicken-and-egg). A CodeBuild image stage would build, tag by commit SHA, push to ECR, and set the task-def image automatically — a plain `git push` of code would ship it. | ☐ |
| D3 | Smoke test after each deploy, as a gate | Today nothing tests the system between stages, so Stage is only a second deploy. A `MODE=smoke` CodeBuild action after each Apply checks the live site: `/health` returns 200 and a category search returns results. Deploy-Prod (and its approval) only starts if Stage's smoke test passes. This is what turns Stage into a rehearsal for Prod. | ☐ |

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

## Cross-cutting conventions
- Every milestone is a PR that flows dev → stage → prod through the pipeline, with prod gated.
- Naming: `curio-<env>-<purpose>`, for example `curio-dev-vpc`.
- Tags on everything: `Application=curio`, `Environment=<env>`, `Owner=rrdog`, `ManagedBy=terraform`.
- One ADR per decision, recorded when the decision is made and linked from the status table.
