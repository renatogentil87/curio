# Foundations Architecture Decisions

A grouped log of the foundational platform decisions for ShopFlow: the landing zone, the environment model, and the Terraform state backend. Same ADR format (Context, Decision, Consequences) as `0001-record-architecture-decisions.md`. If a decision here is reversed later, I supersede it in place with a dated note rather than deleting it.

---

## FND-1: Landing zone via AWS Control Tower, workloads in a Workloads OU
- **Status:** Accepted
- **Date:** 2026-11-25

### Context
ShopFlow is meant to be a realistic multi-account project. It needs governance, guardrails, and centralized audit logging from the start, not a single hand-managed account.

### Decision
Use AWS Control Tower for the landing zone. Place the workload accounts (`shopflow-dev`, `stage`, `prod`) under a Workloads OU, enrolled in Control Tower so they are governed automatically. Keep the shared accounts (management, Log Archive, Audit) clean, with no application workloads in them. Rely on the Control Tower organization CloudTrail and the Config aggregator for cross-account logging and compliance, and do not create per-account CloudTrail trails.

### Consequences
- Guardrails, the org trail, and Config come configured out of the box.
- Workloads never run in the management, Log Archive, or Audit accounts, which keeps duties separated.
- There are no per-account trails, which avoids duplicate CloudTrail charges, since the org trail already covers every enrolled account.
- Control Tower landing-zone version upgrades become an ongoing operational task.
- Resources are created in the workload accounts, and logging flows to the shared accounts with no action needed there.

---

## FND-2: Three separate accounts for dev, stage, and prod
- **Status:** Accepted
- **Date:** 2026-11-25

### Context
The application needs isolated environments so I can promote changes safely and mirror a real SDLC.

### Decision
Use three separate AWS accounts (`shopflow-dev`, `shopflow-stage`, `shopflow-prod`) under the Workloads OU, each enrolled in Control Tower. The application layer promotes dev → stage → prod through the pipeline, with a manual approval gate before prod. Each account holds its own VPC.

### Consequences
- Strong blast-radius isolation and least privilege per environment. A dev credential cannot touch prod.
- A natural home for per-account resources, including each account's own Terraform state (see FND-3).
- More accounts to manage, though Control Tower automates enrollment and guardrails.
- The prod approval gate enforces promotion discipline.

---

## FND-3: Per-account Terraform state backend (S3 with native locking)
- **Status:** Accepted
- **Date:** 2026-11-25

### Context
Terraform needs remote state before the pipeline can run, and the multi-account model (FND-2) means state should live with the account it manages. State also contains secrets in plaintext, so it must be protected.

### Decision
Each account gets its own S3 state bucket in that account (dev state in the dev account, and so on), with versioning on, encryption on, and Block Public Access on. Use S3 native state locking through `use_lockfile = true` rather than a DynamoDB lock table, since DynamoDB-based locking is deprecated in the Terraform S3 backend. Backend blocks cannot take variables, so each environment has its own directory (`infra/envs/dev|stage|prod/`) with its own `backend.tf` pointing at that account's bucket. Bootstrap each account's backend by creating the bucket with local state, then running `terraform init -migrate-state`.

### Consequences
- State is isolated per account, so dev credentials cannot read or write prod state.
- There is no DynamoDB table to create or manage, since the native lockfile handles locking.
- The backend is bootstrapped once per account, which is repetition I accept.
- Backend values are hardcoded per environment directory rather than variable-driven, which is a Terraform constraint rather than a choice.
- Versioning gives me recovery from a corrupted or accidental state write.
