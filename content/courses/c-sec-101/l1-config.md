# AWS Config: tracking resource configuration

AWS Config records how your AWS resources are configured and how that
configuration changes over time. It answers questions like "what did this
security group look like last Tuesday?" and "which of my buckets allow public
access right now?". It is one of the main services for auditing and compliance.

## How it works

**Configuration recorder.** Config only sees what you tell it to record. You
turn on a configuration recorder in each Region and choose which resource types
to record (for example all supported types, or only EC2 and S3).

**Configuration items.** Each time a recorded resource changes, Config captures
a *configuration item*: a point-in-time snapshot of the resource's settings,
its relationships to other resources, and metadata such as when it changed.
The series of configuration items for one resource is its configuration
history.

**Delivery channel.** Config delivers configuration history and snapshot files
to an Amazon S3 bucket, and can send change notifications to an Amazon SNS
topic.

## Rules: checking configuration against what you expect

A **Config rule** evaluates resources and marks each one `COMPLIANT` or
`NON_COMPLIANT`.

- **AWS managed rules** are written by AWS and only need parameters. Examples
  include checking that S3 buckets block public access, that EBS volumes are
  encrypted, or that security groups do not allow SSH from anywhere.
- **Custom rules** run your own logic, written with AWS Lambda or with
  CloudFormation Guard.

Rules are triggered in two ways:

| Trigger | When it runs | Good for |
|---|---|---|
| Configuration change | When a resource in scope changes | Settings on a resource, such as encryption on a volume |
| Periodic | On a schedule (for example every 24 hours) | Account-level checks, such as whether CloudTrail is enabled |

You can limit a rule's scope to certain resource types or to resources with a
specific tag, so one rule does not flag resources it was never meant to check.

## Working across many accounts

- **Aggregators** collect configuration and compliance data from many accounts
  and Regions into one view.
- **Conformance packs** deploy a collection of rules (and optional remediation)
  as a single unit, often mapped to a compliance framework.
- With AWS Organizations, an administrator account can deploy **organization
  rules** to every member account at once.

## Fixing what rules find

A rule can be linked to a **remediation action**, which is an AWS Systems
Manager Automation document. Remediation can run when you choose it, or
automatically each time a resource becomes non-compliant. Start with manual
remediation until you trust the rule, because automatic changes to production
resources can surprise people.

## Try it

List the rules in your account and their current compliance:

```bash
aws configservice describe-compliance-by-config-rule \
  --query 'ComplianceByConfigRules[].[ConfigRuleName,Compliance.ComplianceType]' \
  --output table
```

## Key points

- Config records configuration items for the resource types you choose, per
  Region.
- Rules evaluate those resources as compliant or non-compliant, on change or on
  a schedule.
- Aggregators, conformance packs and organization rules scale Config to many
  accounts.
- Config detects and reports. Preventing a change in the first place is the job
  of tools like IAM policies and service control policies.

*Sample content for the Curio learning platform. Check the AWS Config Developer
Guide for the current list of managed rules and pricing.*
