# Security Architecture Decisions

A grouped log of security-related decisions for ShopFlow. Each entry uses the ADR format (Context, Decision, Consequences) from `0001-record-architecture-decisions.md`. I keep them in one security file by preference rather than as separate numbered ADRs. If a decision here is reversed later, I supersede it in place with a dated note rather than deleting it.

> Note (2026-11-27): the pipeline moved from GitHub Actions with OIDC to AWS CodePipeline with a CodeBuild service role, because the lab organization blocks external OIDC federation. Where these decisions say "the pipeline deploy role", read it as the CodeBuild service role that assumes the per-account deployer role. The intent of each decision is unchanged.

---

## SEC-1: Alert on a Config compliance change, not on raw configuration changes
- **Status:** Accepted
- **Date:** 2026-11-25

### Context
While I am actively building, resources change constantly. Subscribing a person to AWS Config's raw configuration-item stream, where every change sends an email, produces noise no one can act on, and it trains you to ignore the alerts. What matters is when a resource ends up in a state I did not want.

### Decision
Do not notify humans on the raw Config configuration-change stream. Instead:
- Define the desired state as AWS Config Rules (managed and custom), for example checks for public buckets, open security groups, and unencrypted volumes.
- Alert only when a rule's compliance state changes to `NON_COMPLIANT`, through an EventBridge rule that matches:
  ```json
  {
    "source": ["aws.config"],
    "detail-type": ["Config Rules Compliance Change"],
    "detail": {
      "messageType": ["ComplianceChangeNotification"],
      "newEvaluationResult": { "complianceType": ["NON_COMPLIANT"] }
    }
  }
  ```
  routed to SNS, and optionally narrowed by `configRuleName` or `resourceType`.

### Consequences
- The alerts carry signal. I hear about rule violations rather than routine edits.
- I have to define and maintain a set of Config Rules, which is ongoing effort I accept.
- A change that violates no rule is not surfaced, which is the intended behavior.
- In dev I scope the rules to the security-critical checks so expected churn does not alert. In prod I run the full set.

---

## SEC-2: Treat any change made outside the pipeline deploy role as unexpected
- **Status:** Accepted
- **Date:** 2026-11-25

### Context
All infrastructure changes are meant to flow through the Terraform pipeline. A change made any other way (the console, a manual CLI call, a different principal) is drift and a possible incident. I want a precise definition of "unexpected" so that an alert actually means something went wrong.

### Decision
Define an unexpected change as any resource mutation not made by the pipeline's deploy role. Detect it two ways:
- Run `terraform plan` drift detection on a schedule in CI. A non-empty plan means something changed out of band.
- Use EventBridge on CloudTrail management events, filtering out the pipeline deploy role's identity, so an alert fires only when some other principal mutated a resource.

In prod, additionally restrict mutation to the pipeline role with an SCP, so a non-pipeline change is blocked outright rather than only detected. Dev stays open for hands-on learning with looser alerting.

### Consequences
- "Unexpected" has a precise meaning: `NON_COMPLIANT` against a rule (SEC-1), or a non-empty `terraform plan`, or a mutation by a principal other than the pipeline role.
- In prod the SCP enforces the model instead of relying on detection alone.
- Emergency manual fixes in prod need a defined break-glass path, which is a future decision.
- Dev churn is expected and I deliberately do not alert on it.

---

## SEC-3: Human console access is read-only, admin is break-glass, all changes go through the pipeline
- **Status:** Accepted
- **Date:** 2026-11-25

### Context
Control Tower set up IAM Identity Center as the SSO entry point across the ShopFlow accounts. Per SEC-2, all infrastructure changes flow through the pipeline, so human console access exists for visibility rather than routine change. Access is granted by assigning a group to a permission set in an account, and the best practice is to assign groups rather than individual users.

### Decision
- One Identity Center identity per person, a single user rather than one per account. Access is granted through groups, never direct user-to-account assignments.
- A `shopflow-readonly` group maps to the `AWSReadOnlyAccess` permission set in dev, stage, and prod. This is the everyday login for a console overview.
- A `shopflow-admin` group maps to the `AWSAdministratorAccess` permission set and is break-glass. Dev may use it freely for learning; prod uses it only in a genuine break-glass situation.
- The pipeline uses its own deploy role, separate from Identity Center, and it performs all resource modifications. Human SSO access never needs write for normal work.
- A permission set is defined once and reused across accounts. The assignments are per account.

### Consequences
- Duties are cleanly separated: humans read, the pipeline changes. This reinforces SEC-2.
- Any use of `shopflow-admin`, especially in prod, is by definition an out-of-pipeline action, so it should be logged, alerted (SEC-2 detection), and ideally time-bound. A formal break-glass procedure for prod is a future decision.
- Onboarding is simple, since adding a person is a group membership with no per-account user setup.
- Routine console mistakes are structurally prevented, because everyday access is read-only, while Terraform stays the single path to change.
