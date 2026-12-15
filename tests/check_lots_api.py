"""Checks GET /api/twelvedays/v1/lots/next against an answer worked out independently
from the raw contest CSV files.

Usage: python3 tests/check_lots_api.py <dataset dir> [base url]
"""
import base64
import os
import csv
import json
import sys
import urllib.error
import urllib.request
from datetime import date, timedelta

DATASET = sys.argv[1]
BASE = sys.argv[2] if len(sys.argv) > 2 else "http://localhost:52773"
# The login the checks sign in with: IRIS_USER / IRIS_PASSWORD, or the image's SuperUser / SYS.
AUTH = "Basic " + base64.b64encode((os.environ.get("IRIS_USER", "SuperUser") + ":" + os.environ.get("IRIS_PASSWORD", "SYS")).encode()).decode()
SHIP = date(2026, 12, 11)
CUTOFF = SHIP + timedelta(days=21)


def get(path):
    req = urllib.request.Request(BASE + path, headers={"Authorization": AUTH})
    try:
        with urllib.request.urlopen(req) as resp:
            return resp.status, json.load(resp)
    except urllib.error.HTTPError as err:
        return err.code, json.load(err)


def expected_next_lots():
    lots = {}
    with open(f"{DATASET}/productInventory.csv", newline="", encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            qty = float(row["Quantity"])
            expires = date.fromisoformat(row["ExpirationDate"][:10])
            if qty > 0 and expires > CUTOFF:
                lots.setdefault(row["ProductId"], []).append((row["ExpirationDate"], row["id"], qty))
    return {part: sorted(v)[0] for part, v in lots.items()}


failures = []


def check(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name + (f"  ({detail})" if detail and not ok else ""))
    if not ok:
        failures.append(name)


expected = expected_next_lots()
for part, (expires, uid, qty) in sorted(expected.items()):
    status, body = get(f"/api/twelvedays/v1/lots/next/{part}")
    lot = body.get("lot") or {}
    check(f"{part} next lot", status == 200 and lot.get("uid") == uid and lot.get("quantity") == qty,
          f"got {status} {lot.get('uid')} {lot.get('quantity')}, want {uid} {qty}")

# Day 21 is too soon: the three lots expiring on 2027-01-01 must be skipped.
for part in ("PART004", "PART007", "PART011"):
    _, body = get(f"/api/twelvedays/v1/lots/next/{part}")
    boundary = [s for s in body["skipped"] if s["expires"].startswith("2027-01-01")]
    check(f"{part} skips the Jan 1 lot", len(boundary) == 1 and boundary[0]["reason"] == "expires within 21 days")

_, body = get("/api/twelvedays/v1/lots/next/PART002")
check("PART002 day-22 lot ships", body["lot"]["expires"].startswith("2027-01-02") and body["lot"]["daysLeft"] == 22)

_, body = get("/api/twelvedays/v1/lots/next/PART001")
check("PART001 empty lot is skipped", any(s["reason"] == "empty" for s in body["skipped"]))

status, body = get("/api/twelvedays/v1/lots/next/PART008?quantity=500")
check("PART008 pick of 500 is 120 short", status == 200 and body["pick"]["picked"] == 380 and body["pick"]["short"] == 120)

status, body = get("/api/twelvedays/v1/lots/next/PART004?minDays=0")
check("minDays=0 allows the earliest unexpired lot", body["lot"]["expires"].startswith("2026-12-15"))

status, body = get("/api/twelvedays/v1/lots/next/PROD001")
check("basket with no lots returns 404 no stock", status == 404 and body["error"] == "no stock")

status, body = get("/api/twelvedays/v1/lots/next/NOPE")
check("unknown item returns 404", status == 404 and body["error"] == "unknown item")

status, _ = get("/api/twelvedays/v1/lots/next/PART004?shipDate=tomorrow")
check("bad shipDate returns 400", status == 400)

status, _ = get("/api/twelvedays/v1/lots/next/PART004?shipDate=2026-02-30")
check("date that does not exist returns 400", status == 400)

status, _ = get("/api/twelvedays/v1/lots/next/PART004?shipDate=9999-12-31&minDays=999")
check("date far out of range returns 400", status == 400)

status, body = get("/api/twelvedays/v1/lots/next/part004")
check("item id in lower case answers with the stored id", status == 200 and body["item"] == "PART004")

status, body = get("/api/twelvedays/v1/lots/next/PART004?quantity=&minDays=&shipDate=")
check("empty parameters mean the defaults", status == 200 and body["shipDate"] == "2026-12-11" and body["minDays"] == 21)

print(f"\n{'All checks passed' if not failures else f'{len(failures)} check(s) failed'}")
sys.exit(1 if failures else 0)
