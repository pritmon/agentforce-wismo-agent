# Mock OMS — external order service

A tiny [FastAPI](https://fastapi.tiangolo.com/) app that stands in for the
**external Order Management System** (SAP, a legacy OMS, a 3PL tracking API,
etc.) a production WISMO agent would read from. It is intentionally **not** part
of the Salesforce metadata deploy — it exists to demonstrate the *integration
pattern* and to let you show an "Apex callout" path without a real backend.

In this demo the Agentforce action (`GetOrderStatus`) reads from the `Order__c`
object **inside** Salesforce. This service shows the alternative: how that same
action would reach an **external** system of record.

## Run it

```bash
cd mock-oms
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
uvicorn main:app --reload --port 8000
```

Interactive docs: http://127.0.0.1:8000/docs

## Endpoints

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/health` | Liveness check + order count |
| `GET` | `/orders/{orderNumber}?email=...` | Verified lookup (404 if no match) |
| `POST` | `/orders/lookup` | Same check, JSON body — the shape a callout uses |

Verification mirrors the Apex action exactly: details are returned **only** when
the order number **and** email match the same record, and the "not found" message
is identical whether the order is missing or the email is wrong (no info leak).

### Examples

```bash
# Match
curl "http://127.0.0.1:8000/orders/WISMO-1001?email=alex.customer@example.com"

# Email mismatch → generic 404, no detail leaked
curl "http://127.0.0.1:8000/orders/WISMO-1001?email=someone.else@example.com"

# POST form (callout shape)
curl -X POST http://127.0.0.1:8000/orders/lookup \
  -H "Content-Type: application/json" \
  --data '{"orderNumber":"WISMO-1002","email":"jordan.buyer@example.com"}'
```

## How Salesforce would call this in production

You would **not** query `Order__c` directly if the OMS is the system of record.
Instead the invocable action makes a governed callout. Two common patterns:

### 1. Apex callout (direct)

```apex
// 1. Add the host as a Named Credential (Setup ▸ Named Credentials),
//    e.g. callout:Mock_OMS  → https://oms.internal.example.com
// 2. Call it from the invocable action instead of SOQL:

HttpRequest req = new HttpRequest();
req.setEndpoint('callout:Mock_OMS/orders/lookup');
req.setMethod('POST');
req.setHeader('Content-Type', 'application/json');
req.setBody(JSON.serialize(new Map<String, String>{
    'orderNumber' => orderNumber,
    'email'       => customerEmail
}));
req.setTimeout(10000); // fail fast; the agent should degrade gracefully

HttpResponse res = new Http().send(req);
if (res.getStatusCode() == 200) {
    // parse res.getBody() into the Response the agent reads
}
```

**Why a Named Credential:** it keeps the base URL and auth (OAuth / API key /
mTLS) out of code and out of git. Nothing secret is committed — see the repo
`.gitignore`.

### 2. MuleSoft / integration layer (recommended at scale)

```
Agentforce action ──▶ MuleSoft API (System API)
                         ├─ orchestration, retries, circuit breaker
                         ├─ caching of hot order lookups
                         ├─ field mapping SAP ⇄ Salesforce
                         └─ one audited, rate-limited entry point
                      ──▶ SAP / OMS / carrier APIs
```

Prefer this when more than one consumer needs order data, when the backend is
rate-limited or slow, or when you want a single place for observability,
retries, and transformation. The Apex action then calls the MuleSoft endpoint
(again via a Named Credential) and stays thin.

> This mock returns static, fabricated data. Swap in your real OMS behind the
> same contract and the Apex/MuleSoft wiring above is unchanged.
