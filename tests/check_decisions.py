"""Checks the plan's decisions end to end, through SCO's own APIs.

  1. Every open decision (PLAN- Issue) names the analysis process, and SCO's issue analysis has priced
     its options: the Issue waits in workflow, and its latest analysis (read from SCO's data API) has
     options A and B, A recommended.
  2. The option prices follow from the plan (GET /plan, itself checked against the raw CSV files by
     check_plan.py): A loses nothing; B costs the value of the Christmas orders it leaves off the shelf
     by Christmas Eve (pack early, chase) or still promised after Christmas (re-promise). timeImpact is
     the days to the pack day, or to the day the receipt is needed.
  3. Answering works: A on a pack-early decision moves the order's requested ship date in SCO's sales
     order to the pack day, and A on a re-promise moves each order's committed delivery date to the day
     it is on the shelf (both read back from SCO's data API). SCO closes the Issue with Sam's note, the
     answer lists every change, and the next plan packs the order early or no longer re-promises.
  4. Undo puts every date back, opens the decision again, and SCO prices it again.

Usage: python3 tests/check_decisions.py [base url]
"""
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.request
from datetime import date

BASE = sys.argv[1] if len(sys.argv) > 1 else "http://localhost:52773"
AUTH = "Basic " + base64.b64encode((os.environ.get("IRIS_USER", "SuperUser") + ":" + os.environ.get("IRIS_PASSWORD", "SYS")).encode()).decode()
TD, SCO = "/api/twelvedays/v1", "/api/SC/scdata/v1"
PROCESS = "TwelveDays.BP.DecisionAnalysis"
failures = []


def call(method, path, body=None):
    req = urllib.request.Request(BASE + path, method=method, headers={"Authorization": AUTH, "Content-Type": "application/json"},
                                 data=json.dumps(body).encode() if body is not None else None)
    try:
        with urllib.request.urlopen(req, timeout=300) as resp:
            return resp.status, json.load(resp)
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def get(path):
    status, body = call("GET", path)
    if status != 200:
        raise SystemExit(f"GET {path} answered {status}: {body}")
    return body


def check(ok, what):
    print(("PASS  " if ok else "FAIL  ") + what)
    if not ok:
        failures.append(what)


def wait_for(what, test, seconds=300):
    """Polls test() until it returns something true; SCO's queue starts one analysis every few seconds."""
    end = time.time() + seconds
    while time.time() < end:
        got = test()
        if got:
            return got
        time.sleep(3)
    check(False, f"{what} within {seconds} s")
    return None


def issue(uid):
    return get(f"{SCO}/issues/{uid}")


def priced(uid):
    i = issue(uid)
    a = i.get("latestAnalysis") or {}
    return i if i["status"] == "workflow" and a.get("status") == "workflow" and a.get("processName") == PROCESS else None


def closed(uid):
    i = issue(uid)
    return i if i["status"] == "closed" else None


def replanned(test):
    """Plans again (waiting while the plan an answer started is still running) and returns the plan if test(plan)."""
    status, _ = call("POST", TD + "/plan/refresh")
    if status not in (200, 409, 429, 503):
        check(False, f"POST /plan/refresh answered {status}")
    plan = get(TD + "/plan")
    return plan if test(plan) else None


# ---- 1. every open decision is priced by SCO's issue analysis
plan = get(TD + "/plan")
asof = date.fromisoformat(plan["asOf"])
decisions = [d for d in get(TD + "/decisions") if d["status"] != "closed"]
check(len(decisions) >= 1, f"{len(decisions)} open decisions")
issues = {}
for d in decisions:
    i = wait_for(f"{d['uid']} priced by SCO's issue analysis", lambda: priced(d["uid"]))
    if not i:
        continue
    issues[d["uid"]] = i
    options = sorted(i["latestAnalysis"]["scenarios"], key=lambda s: s["optionNumber"])
    check([s["optionNumber"] for s in options] == ["A", "B"], f"{d['uid']} options A and B")
    check(options[0]["recommended"] == 1 and options[1]["recommended"] == 0, f"{d['uid']} recommends A")

# ---- 2. option prices from the plan
orders = {o["salesOrderId"]: o for o in plan["orders"]}
receipts = {r["receiptId"]: r for r in plan["receipts"]}
days = lambda d: (date.fromisoformat(d) - asof).days
for uid, i in issues.items():
    cost = {s["optionNumber"]: float(s["costImpact"]) for s in i["latestAnalysis"]["scenarios"]}
    when = {s["optionNumber"]: float(s["timeImpact"]) for s in i["latestAnalysis"]["scenarios"]}
    kind, _, key = uid[len("PLAN-"):].partition("-")
    if kind == "EARLY":
        o = orders[key]
        value, left = o["orderValue"], days(o["decidedPackDay"])
    elif kind == "REPROMISE":
        mine = [o for o in orders.values() if o["customerId"] == key and o["repromise"]]
        value, left = sum(o["orderValue"] for o in mine), min(days(o["decidedPackDay"]) for o in mine)
    else:
        r = receipts[key]
        value, left = r["valueAtRisk"], days(r["neededBy"])
    check(abs(cost["A"]) < 0.01 and abs(cost["B"] - value) < 0.01, f"{uid} A $0, B ${value:,.2f} (SCO says ${cost['B']:,.2f})")
    check(when["A"] == left == when["B"], f"{uid} {left} days to act")

# ---- 3 and 4. answer, read SCO back, undo
def answer_and_undo(uid, field, expected, plan_says, plan_back):
    """expected: {sales order uid: the date the answer should write into field}."""
    # An earlier answer re-plans, which may price this decision again: answer the latest pricing.
    wait_for(f"{uid} priced by SCO", lambda: priced(uid))
    before = {oid: get(f"{SCO}/salesorders/{oid}")[field] for oid in expected}
    note = "Check script: agreed on the phone."
    status, _ = call("POST", f"{TD}/decisions/{uid}/decide", {"option": "A", "comment": note})
    check(status == 202, f"decide {uid} option A answered {status}")
    done = wait_for(f"{uid} closed by SCO after the answer", lambda: closed(uid), 90)
    if done:
        check(done.get("resolutionNote") == note and done.get("resolutionType") == "bpl", f"{uid} closed by the process with Sam's note")
    for oid, day in expected.items():
        now = get(f"{SCO}/salesorders/{oid}")[field]
        check(str(now)[:10] == day, f"order {oid[:8]} {field} {str(now)[:10]} in SCO (want {day})")
    mine = next(d for d in get(TD + "/decisions") if d["uid"] == uid)
    a = mine.get("decision") or {}
    check(a.get("option") == "A" and len(a.get("changes", [])) == len(expected), f"{uid} answer lists {len(expected)} change(s)")
    check(wait_for("the plan after the answer", lambda: replanned(plan_says), 180) is not None, f"the plan follows {uid}'s answer")
    status, body = call("POST", f"{TD}/decisions/{uid}/undo")
    check(status == 200 and body.get("restored") == len(expected), f"undo {uid} restored {body.get('restored')} date(s) ({status})")
    for oid in expected:
        check(get(f"{SCO}/salesorders/{oid}")[field] == before[oid], f"order {oid[:8]} {field} back to {str(before[oid])[:10]}")
    check(plan_back(get(TD + "/plan")), f"the plan is back as it was for {uid}")
    check(wait_for(f"{uid} priced again by SCO", lambda: priced(uid)) is not None, f"{uid} waits for Sam again")


early = next((u for u in sorted(issues) if u.startswith("PLAN-EARLY-")), None)
if early:
    oid = early[len("PLAN-EARLY-"):]
    pack = orders[oid]["decidedPackDay"]
    answer_and_undo(early, "requestedShipDate", {oid: pack},
                    lambda p: next(o for o in p["orders"] if o["salesOrderId"] == oid)["outcome"] == "OnShelf",
                    lambda p: next(o for o in p["orders"] if o["salesOrderId"] == oid)["outcome"] == "ShipEarly")

promise = next((u for u in sorted(issues) if u.startswith("PLAN-REPROMISE-")), None)
if promise:
    cust = promise[len("PLAN-REPROMISE-"):]
    mine = {o["salesOrderId"]: o["decidedOnShelf"] for o in orders.values() if o["customerId"] == cust and o["repromise"]}
    answer_and_undo(promise, "committedDeliveryDate", mine,
                    lambda p: not any(o["repromise"] for o in p["orders"] if o["salesOrderId"] in mine),
                    lambda p: all(o["repromise"] for o in p["orders"] if o["salesOrderId"] in mine))

check(call("POST", f"{TD}/decisions/PLAN-NOPE/decide", {"option": "A"})[0] == 404, "an unknown decision answers 404")
if early:
    check(call("POST", f"{TD}/decisions/{early}/decide", {"option": "Z"})[0] in (400, 409), "an option not offered is refused")
    check(call("POST", f"{TD}/decisions/{early}/close", {"comment": "x"})[0] == 409, "a plan decision is not closed by hand")

print()
print("All checks passed" if not failures else f"{len(failures)} check(s) failed")
sys.exit(1 if failures else 0)
