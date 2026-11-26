"""
Mock OMS / SAP order service for the WISMO agent demo.

This small FastAPI app stands in for the external Order Management System
(SAP, a legacy OMS, a 3PL API, etc.) that a production WISMO agent would read
from via an Apex callout or a MuleSoft flow. It is NOT part of the Salesforce
deploy — it exists to show the integration pattern and to let you demo an
"Apex callout" path without a real backend.

Run locally:
    cd mock-oms
    python3 -m venv .venv && source .venv/bin/activate
    pip install -r requirements.txt
    uvicorn main:app --reload --port 8000

Then:
    GET  http://127.0.0.1:8000/health
    GET  http://127.0.0.1:8000/orders/WISMO-1001?email=alex.customer@example.com
    POST http://127.0.0.1:8000/orders/lookup   (JSON body, see OrderLookup)

All data is fabricated. No real customers, no secrets.
"""

from __future__ import annotations

from datetime import date, timedelta
from typing import Optional

from fastapi import FastAPI, HTTPException, Query
from pydantic import BaseModel, EmailStr, Field

app = FastAPI(
    title="Mock OMS — WISMO demo",
    description="Stand-in order service representing an external SAP/OMS backend.",
    version="1.0.0",
)


# --- Fabricated order dataset (mirrors scripts/apex/seed-orders.apex) ---------
def _d(days: int) -> str:
    return (date.today() + timedelta(days=days)).isoformat()


_ORDERS: dict[str, dict] = {
    "WISMO-1001": {
        "orderNumber": "WISMO-1001",
        "customerEmail": "alex.customer@example.com",
        "status": "In Transit",
        "expectedDelivery": _d(2),
        "delayReason": None,
    },
    "WISMO-1002": {
        "orderNumber": "WISMO-1002",
        "customerEmail": "jordan.buyer@example.com",
        "status": "Delayed",
        "expectedDelivery": _d(6),
        "delayReason": "Severe weather at the regional carrier hub",
    },
    "WISMO-1003": {
        "orderNumber": "WISMO-1003",
        "customerEmail": "sam.shopper@example.com",
        "status": "Delivered",
        "expectedDelivery": _d(-1),
        "delayReason": None,
    },
    "WISMO-1004": {
        "orderNumber": "WISMO-1004",
        "customerEmail": "priya.patel@example.com",
        "status": "Processing",
        "expectedDelivery": _d(5),
        "delayReason": None,
    },
    "WISMO-1005": {
        "orderNumber": "WISMO-1005",
        "customerEmail": "liam.nguyen@example.com",
        "status": "Shipped",
        "expectedDelivery": _d(4),
        "delayReason": None,
    },
    "WISMO-1006": {
        "orderNumber": "WISMO-1006",
        "customerEmail": "maria.garcia@example.com",
        "status": "Delayed",
        "expectedDelivery": _d(9),
        "delayReason": "Supplier backorder on one line item",
    },
    "WISMO-1007": {
        "orderNumber": "WISMO-1007",
        "customerEmail": "chen.wei@example.com",
        "status": "Out for Delivery",
        "expectedDelivery": _d(0),
        "delayReason": None,
    },
    "WISMO-1008": {
        "orderNumber": "WISMO-1008",
        "customerEmail": "olivia.brown@example.com",
        "status": "Cancelled",
        "expectedDelivery": None,
        "delayReason": None,
    },
}

# Identical safe message whether the order is missing or the email mismatches,
# so the service never reveals that an order number exists for someone else.
_NOT_FOUND_MESSAGE = (
    "We couldn't find an order matching those details. Please double-check the "
    "order number and the email address used to place the order."
)


class Order(BaseModel):
    orderNumber: str
    customerEmail: EmailStr
    status: str
    expectedDelivery: Optional[str] = None
    delayReason: Optional[str] = None


class OrderLookup(BaseModel):
    orderNumber: str = Field(..., examples=["WISMO-1001"])
    email: EmailStr = Field(..., examples=["alex.customer@example.com"])


class LookupResult(BaseModel):
    found: bool
    order: Optional[Order] = None
    message: str


def _match(order_number: str, email: str) -> Optional[dict]:
    """Return the order only when number and email both match (case-insensitive)."""
    if not order_number or not email:
        return None
    record = _ORDERS.get(order_number.strip().upper())
    if record and record["customerEmail"].lower() == email.strip().lower():
        return record
    return None


@app.get("/health")
def health() -> dict:
    return {"status": "ok", "orders": len(_ORDERS)}


@app.get("/orders/{order_number}", response_model=LookupResult)
def get_order(
    order_number: str,
    email: EmailStr = Query(..., description="Email on the order; required for verification."),
) -> LookupResult:
    """Verified lookup. Returns 404 with a generic message when it does not match."""
    record = _match(order_number, email)
    if record is None:
        # 404 keeps the HTTP contract honest; the body stays generic on purpose.
        raise HTTPException(status_code=404, detail=_NOT_FOUND_MESSAGE)
    return LookupResult(found=True, order=Order(**record), message="Order found.")


@app.post("/orders/lookup", response_model=LookupResult)
def lookup_order(payload: OrderLookup) -> LookupResult:
    """POST variant — the shape an Apex callout or MuleSoft flow would call."""
    record = _match(payload.orderNumber, payload.email)
    if record is None:
        return LookupResult(found=False, order=None, message=_NOT_FOUND_MESSAGE)
    return LookupResult(found=True, order=Order(**record), message="Order found.")
