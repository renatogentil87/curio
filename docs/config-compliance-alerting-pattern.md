# Design Pattern: Centralized AWS Config Compliance Alerting

**Status:** reference design pattern
**Scope:** a multi-account AWS Organization (Control Tower), with one central governance account and several workload (spoke) accounts.

## Problem
AWS Config evaluates resources in each account, and the resulting compliance events fire on that account's default EventBridge bus rather than centrally. I want one central notification whenever any resource in any workload account becomes `NON_COMPLIANT`, without standing up a notification stack in every account.

## Pattern
Deploy the compliance rules org-wide from the governance account. Then forward each spoke's `NON_COMPLIANT` events, bus to bus, into one central event bus, which routes them to one SNS topic for notification.

```mermaid
flowchart LR
  ORG["Org Config managed rules<br/>(defined once in governance)"]:::gov

  subgraph SPOKE["Spoke account &nbsp;(x3: dev / stage / prod)"]
    direction TB
    RES["Resource becomes<br/>non-compliant"] --> CRULE["Config rule<br/>evaluates"]
    CRULE -->|NON_COMPLIANT event| DBUS[("Default event bus")]
    DBUS --> SRULE["EventBridge rule<br/>match NON_COMPLIANT"]
    SRULE --> STGT["Target:<br/>forward to central bus"]
    FROLE["forwarder IAM role<br/>trusted by events.amazonaws.com<br/>events:PutEvents"]:::role -. assumed by EventBridge .-> STGT
  end

  subgraph CENTRAL["Central / governance account"]
    direction TB
    CBUS[("Custom event bus<br/>shopflow-config-alerts")]
    BPOL["bus policy:<br/>allow Org PutEvents"]:::policy -. guards .-> CBUS
    CBUS --> CRULE2["EventBridge rule<br/>match NON_COMPLIANT"]
    CRULE2 --> CTGT["Target:<br/>send to SNS"]
    CTGT --> SNS["SNS topic<br/>config-rule-alerts"]
    TPOL["topic policy:<br/>allow EventBridge publish"]:::policy -. guards .-> SNS
    SNS --> SUB["Email subscription"] --> USER(["Operator inbox"])
  end

  ORG -. deployed to every account .-> CRULE
  STGT ==>|cross-account forward| CBUS

  classDef gov fill:#e8f0fe,stroke:#3367d6,color:#111;
  classDef role fill:#fde8f0,stroke:#a3356b,color:#111;
  classDef policy fill:#fff4e5,stroke:#d9822b,color:#111;
```

## End-to-end flow
1. An org Config rule (deployed from governance to every account) marks a resource `NON_COMPLIANT`.
2. Config emits a `Config Rules Compliance Change` event onto the spoke's default event bus.
3. A spoke EventBridge rule matches the `NON_COMPLIANT` event.
4. Its target forwards the event to the central custom bus, using the forwarder IAM role, since cross-account delivery requires a role.
5. The central bus's resource policy admits the event because the sender is in the Org.
6. A central rule matches it and its target sends it to the SNS topic, which the topic policy allows.
7. The topic's email subscription delivers the alert.

## Components
| Component | Where | Why it exists |
|---|---|---|
| Config org managed rules | Governance (fan out to all accounts) | Define what non-compliant means and generate the signal |
| Default event bus | Every spoke | Where AWS services such as Config auto-deliver events |
| Spoke EventBridge rule | Each spoke | Match only `NON_COMPLIANT` events |
| Forwarder IAM role | Each spoke | Lets EventBridge deliver cross-account (`events:PutEvents`) |
| Spoke target to central bus | Each spoke | The cross-account forward itself |
| Custom event bus | Central | A dedicated landing bus for the spokes' forwarded events |
| Event bus policy | Central | Allow Org accounts to `PutEvents` onto the bus |
| Central EventBridge rule | Central | Match the forwarded `NON_COMPLIANT` events |
| Central target to SNS | Central | Route matched events to the notification channel |
| SNS topic and topic policy | Central | The channel, with a policy that lets EventBridge publish |
| SNS subscription | Central | The endpoint (email) that receives the alert |

## The two roles (easy to confuse)
| | Spoke deploy role | Forwarder role |
|---|---|---|
| When | Deploy time (`terraform apply`) | Runtime (when an event fires) |
| Assumed by | Terraform (my identity) | The EventBridge service |
| Purpose | Create resources in the spoke account | Deliver an event cross-account |
| Scope | Provisioning permissions | `events:PutEvents` to the central bus only |

## Three permission gates (one per boundary)
1. Forwarder role policy in the spoke, which permits sending out.
2. Event bus policy in the central account, which permits receiving in, scoped to the Org.
3. SNS topic policy in the central account, which permits EventBridge to publish.

## Why centralized rather than a per-account SNS topic
- One notification channel and one subscription to manage instead of one per account.
- One place that owns what happens on non-compliance. Today that is a notification; later it could be a ticket or an auto-remediation.
- Because the bus policy is scoped to the Org, a new workload account is covered as soon as the spoke forwarder is deployed to it.

## Trade-offs and notes
- Compliance events are per-account, and only the central bus is shared, which is why the forwarding hop exists. The Config aggregator centralizes data for viewing, not the events themselves.
- The spoke forwarder is deployed to each account (through provider aliases or a module per account), so adding a new account means deploying the spoke module there.
- This is notification only. Auto-remediation, for example through SSM Automation, is a separate extension off the same events.
