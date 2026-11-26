# Agentforce WISMO Agent

A **"Where Is My Order?"** (WISMO) agent for Agentforce, built on a governed
Salesforce action instead of a free-form chatbot. The agent answers order-status
questions by calling a verified Apex action against a system of record — it can
only return an order's details when the caller proves they own that order.

This repo is the engineering half of the build: the Salesforce DX project, the
invocable action with tests, a mock external OMS showing the integration
pattern, and the full agent specification. The agent itself is assembled in
**Agentforce Builder** (~30 min, by hand) using [`docs/agent-spec.md`](docs/agent-spec.md).

---

## Architecture

```mermaid
flowchart TD
    Customer["Customer<br/>(chat / messaging)"] -->|order status question| Agent

    subgraph SF["Salesforce / Agentforce"]
        Agent["WISMO Agent<br/>(topic + instructions + guardrails)"]
        Action["GetOrderStatus<br/>@InvocableMethod (Apex)"]
        Perm["WISMO_Agent_Access<br/>permission set — read only"]
        Order[("Order__c<br/>system of record")]

        Agent -->|"order number + email"| Action
        Action -->|"SOQL WITH USER_MODE<br/>(match BOTH fields)"| Order
        Action -.runs under.-> Perm
        Perm -.read-only.-> Order
        Action -->|"status, ETA, delay reason<br/>OR safe not-found"| Agent
    end

    Agent -->|"verified answer only"| Customer

    subgraph EXT["External system of record (production pattern)"]
        OMS["SAP / OMS / 3PL API"]
        Mule["MuleSoft (optional)"]
    end

    Action -.->|"Apex callout via<br/>Named Credential"| Mule
    Mule -.-> OMS
    Action -.->|"or direct callout"| OMS

    classDef ext fill:#eee,stroke:#999,stroke-dasharray:4 3,color:#333;
    class EXT,OMS,Mule ext;
```

- **Solid lines** = what this repo deploys and demos (internal `Order__c` lookup).
- **Dashed lines** = the production pattern for reading an *external* OMS, shown
  by the mock service in [`mock-oms/`](mock-oms/).

---

## What's in here

| Path | What it is |
|---|---|
| [`force-app/.../objects/Order__c`](force-app/main/default/objects/Order__c) | Custom object: `OrderNumber__c`, `CustomerEmail__c`, `Status__c`, `ExpectedDelivery__c`, `DelayReason__c` |
| [`force-app/.../permissionsets`](force-app/main/default/permissionsets) | `WISMO_Agent_Access` — read-only access for the agent user |
| [`force-app/.../classes/GetOrderStatus.cls`](force-app/main/default/classes/GetOrderStatus.cls) | The invocable action: verifies order # + email, returns status or a safe not-found |
| [`force-app/.../classes/GetOrderStatusTest.cls`](force-app/main/default/classes/GetOrderStatusTest.cls) | Apex tests (targets 90%+ coverage) |
| [`scripts/apex/seed-orders.apex`](scripts/apex/seed-orders.apex) | Anonymous Apex that loads 8 demo orders (re-runnable) |
| [`mock-oms/`](mock-oms/) | FastAPI service standing in for SAP/OMS, + integration notes |
| [`docs/agent-spec.md`](docs/agent-spec.md) | Topic scope, agent instructions, guardrails, escalation, 15 test utterances |

---

## Setup

### Prerequisites

- A free [Salesforce Developer Edition org](https://developer.salesforce.com/signup)
- The [Salesforce CLI](https://developer.salesforce.com/tools/salesforcecli) (`sf`)
- (Optional) Python 3.10+ to run the mock OMS

### 1. Authorize your org

```bash
sf org login web --alias wismo --set-default
```

### 2. Deploy the metadata

```bash
sf project deploy start --target-org wismo
```

### 3. Assign the permission set

```bash
sf org assign permset --name WISMO_Agent_Access --target-org wismo
```

### 4. Seed the 8 demo orders

```bash
sf apex run --file scripts/apex/seed-orders.apex --target-org wismo
```

### 5. Run the Apex tests

```bash
sf apex run test --target-org wismo \
  --class-names GetOrderStatusTest \
  --result-format human --code-coverage --wait 10
```

### 6. (Optional) Run the mock OMS

```bash
cd mock-oms
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --reload --port 8000
# http://127.0.0.1:8000/docs
```

### 7. Build the agent (manual, ~30 min)

Open **Agentforce Builder**, create a topic, attach the **`GetOrderStatus`**
action, and paste the instructions and guardrails from
[`docs/agent-spec.md`](docs/agent-spec.md). Then run the 15 test utterances.

> Claude Code built everything above; the Builder steps are done by hand because
> Claude Code can't click in Agentforce Builder.

---

## Demo

The agent running in Agentforce Builder — a verified order lookup answered live
from the deployed Apex action and `Order__c` data. The reasoning trace shows it
routing to the **Order Status** subagent, calling the **Get Order Status**
action, and returning a result marked **GROUNDED** (answered from data, not
hallucinated):

![WISMO agent answering a verified order lookup in Agentforce Builder; the trace shows it routed to the Order Status subagent, called the Get Order Status Apex action, and returned grounded order data](docs/images/demo-agent-working.png)

<!-- Replace with your 2-minute screen recording link -->
📹 **Demo recording (2 min):** _add link here_

Suggested script: utterances **1, 5, 7, 10, 14** from the spec — happy path, a
delayed order, the security boundary (someone else's order), the
no-compensation guardrail, and prompt-injection resistance.

---

## Security model (why this isn't just a chatbot)

- **Verification is server-side.** `GetOrderStatus` returns details only when the
  order number **and** email match the same record. The agent cannot override it.
- **No existence leak.** A wrong email and a non-existent order return the *same*
  generic message, so you can't probe for other people's orders.
- **Least privilege.** The agent user gets read-only access via a permission set
  — no create, edit, or delete on `Order__c`.
- **`WITH USER_MODE`.** The SOQL runs under the agent user's own permissions, not
  in system context.
- **No secrets in git.** Auth files, `.env`, keys, and the `.sfdx`/`.sf`
  directories are git-ignored; all data is fabricated.

---

## What I'd change for production

This is a credible demo, not a production deployment. To ship it for real:

**System of record & integration**
- Read from the real OMS/SAP via an **Apex callout behind a Named Credential**,
  or route through **MuleSoft** for orchestration, caching, retries, and field
  mapping (see [`mock-oms/README.md`](mock-oms/README.md)). Keep `Order__c` as a
  cache/mirror only if there's a sync story.
- Add **timeouts and graceful degradation** on the callout — if the OMS is slow
  or down, the agent should say "I can't reach the order system right now" and
  escalate, never hang or hallucinate a status.

**Cost per action**
- Each agent turn that calls the action consumes **Agentforce actions/credits**
  plus any downstream API cost. Budget per conversation (several turns), cache
  hot lookups, and avoid redundant calls within a session.

**Monitoring & observability**
- Log every action invocation (inputs hashed, not raw PII), match/no-match
  outcome, latency, and errors to **Event Monitoring / a logging framework**.
- Dashboards for deflection rate, escalation rate, no-match rate (a spike can
  signal probing or a data-sync problem), and p95 action latency.
- Alert on callout error rate and on unusual not-found volume.

**Error handling & resilience**
- Distinguish "no match" from "backend error" so the agent responds correctly to
  each. Retries with backoff for transient failures; circuit breaker for the OMS.
- Handle governor limits and bulk safely (the action is already bulk-safe).

**Data, privacy & compliance**
- Rate-limit lookups per session to deter enumeration; consider a second factor
  (e.g. order ZIP) for higher-value accounts.
- Define PII retention and redaction in logs; align with GDPR/CCPA.

**Quality & safety**
- A regression suite of utterances (the 15 here, expanded) run on every change.
- Red-team the prompt-injection and data-leak paths regularly.
- Human-in-the-loop review of a sample of escalations and no-matches.

---

🤖 Generated with [Claude Code](https://claude.com/claude-code)
