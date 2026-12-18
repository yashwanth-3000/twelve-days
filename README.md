<div align="center">

<img src="docs/images/logo.png" alt="Twelve Days logo: a gift tag marked 12" width="96" height="96">

# Twelve Days

**The packing plan for the run-up to Christmas, built on InterSystems Supply Chain Orchestrator.**

[![checks](https://github.com/yashwanth-3000/twelve-days/actions/workflows/checks.yml/badge.svg)](https://github.com/yashwanth-3000/twelve-days/actions/workflows/checks.yml)
[![Open Exchange](https://img.shields.io/badge/Open%20Exchange-Twelve%20Days-1f6f43)](https://openexchange.intersystems.com/package/Twelve-Days)
[![IPM](https://img.shields.io/badge/IPM-twelve--days%201.1.1-1f6f43)](https://openexchange.intersystems.com/package/Twelve-Days)
[![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)

</div>

<table>
<tr>
<td width="50%" align="center" valign="top">
<a href="https://youtu.be/hdwEjMXwtAQ"><img src="https://img.youtube.com/vi/hdwEjMXwtAQ/maxresdefault.jpg" alt="Watch the Twelve Days film on YouTube" width="100%"></a>
<br>
<a href="https://youtu.be/hdwEjMXwtAQ"><img src="https://img.shields.io/badge/%E2%96%B6%20Watch%20the%20film-4%3A38-c4302b?style=for-the-badge&logo=youtube&logoColor=white" alt="Watch the film, 4:38"></a>
<br>
<sub>Sam's Monday morning, from the packing plan to a decision recorded in SCO</sub>
</td>
<td width="50%" align="center" valign="top">
<a href="https://twelve-days.developer.iris-cloud.app/twelvedays/"><img src="docs/images/live-demo.png" alt="Open the online demo: the Plan page, 216 of 216 Christmas orders on the shelf in time" width="100%"></a>
<br>
<a href="https://twelve-days.developer.iris-cloud.app/twelvedays/"><img src="https://img.shields.io/badge/Try%20it%20live-online%20demo-1f6f43?style=for-the-badge" alt="Try it live"></a>
<br>
<sub>Sign in as <code>demo</code> / <code>holiday-rush</code>. Visitors' answers are undone every 30 minutes.</sub>
</td>
</tr>
</table>

**TL;DR** Twelve Days plans every open gift-basket order day by day from SCO's own data. All 216 orders
wanted by Christmas Eve can reach the shelf in time if 12 are packed early and 82 promises are
corrected. Those decisions become SCO Issues: SCO's issue analysis prices each one, Sam answers, and
the answer is written back to SCO. A storm forecast becomes humidity alerts per warehouse zone, and
ship notices travel as OASIS UBL 2.1 documents through SCO's production. One
`docker compose up -d --build` installs it all.

## How it works, in pictures

<p align="center"><img src="docs/images/walkthrough-decision.png" alt="A decision start to finish. 1, from the film: Northpoint Foods' 3 baskets, packed on their ship day Tue 22 Dec, reach the shelf Sat 26 Dec. 2, the Decisions page: SCO's issue analysis prices A, customer takes it early (nothing misses Christmas), and B, customer keeps the date ($130 misses Christmas). 3, Sam records A with a note. 4, What changed in SCO: order bb7cbb4d ship date Tue 22 Dec to Sun 20 Dec. 5, from the film: on the shelf Thu 24 Dec, Christmas Eve." width="100%"></p>

<details>
<summary><b>How these five steps run inside SCO</b></summary>

1. **The plan finds it.** Packing is simulated day by day. An order that reaches its store after
   Christmas Eve but could be packed earlier becomes an SCO Issue, `PLAN-EARLY-{order}`.
2. **SCO prices it.** The Issue names `TwelveDays.BP.DecisionAnalysis` as its process, so SCO's issue
   analysis (`runissueanalysis`) runs it. The process adds one action scenario per ending: cost is the
   value of Christmas orders that miss Christmas, time is the days left to act.
3. **Sam answers.** The process waits as an Interoperability Workflow task for the role *Twelve Days
   Planner*: on the Decisions page or in IRIS's Workflow inbox. Recording A completes the task
   through SCO's `completeissueworkflow`.
4. **SCO is changed.** The process writes the sales order's `requestedShipDate` through SCO's data
   API, keeps each changed field in `TwelveDays.Data.DecisionChange`, and SCO closes the Issue with
   Sam's note. **Undo** writes the old date back and reopens the Issue.
5. **The plan runs again** on the changed data, and the order is on the shelf Thu 24 Dec.

</details>

What the plan finds in the contest data (snapshot day Fri 11 Dec 2026):

| Orders wanted by Christmas Eve | 216 |
|---|---|
| promised in time today | 134 |
| on the shelf in time as the orders stand | 204 |
| **on the shelf in time with today's decisions** | **216** |

- **Pack 12 orders early.** Their requested ship day (21-23 Dec) is too late for the 4-day trip to the store.
- **Re-promise 82 orders** (one Issue per customer). They are promised after Christmas, but the plan gets them there in time.
- **Christmas is safe on stock; the promises are wrong.** The plan was tested hard. Every supplier as late as it has ever been: still 216. Every lot in the zones forecast to get damp thrown away: still 216. Both at once: still 216.

What it does that SCO alone does not:

- **A plan, not a dashboard.** Packing is simulated day by day (capacity, inbound, the 4-day trip to
  the store), so it says which order lands when, not only which order is late.
- **Decisions answered in SCO.** SCO's issue analysis runs Twelve Days' business process, prices each
  way a decision can end, and waits for Sam as a Workflow task. Sam's answer is written to SCO's sales
  orders, shipments or purchase orders, and Undo puts every date back.
- **Kept in step.** Each re-plan updates the Issues it raised; one a person closed stays closed.
- **Stress-tested.** Every supplier as late as it has ever been, and every damp lot thrown away:
  still 216.
- **Weather inside the warehouse.** The outdoor dew point becomes each zone's own humidity; a lot is at
  risk only after 3 damp hours in a row.
- **Ship notices in UBL.** Each store gets an OASIS UBL 2.1 DespatchAdvice with the lots in its
  baskets, and a supplier's notice updates SCO's shipment and the plan.

| Today's decisions, priced by SCO's issue analysis | Next lot to ship, and why sooner lots were skipped |
|---|---|
| ![Decisions view: a pack-early decision with the two ways SCO's issue analysis priced it, customer takes it early (recommended) or keeps the date, a note field and Record A in SCO](docs/images/decisions.png) | ![Lots view: lot PART004-20270104-01 ships; five lots that expire sooner are listed with the reason](docs/images/lots.png) |
| **Warehouse humidity by zone** | **IRIS BI dashboard** |
| ![Humidity view: forecast humidity per zone over four days, and the lots above their limit in each zone](docs/images/humidity.png) | ![IRIS BI dashboard Holiday Rush: Christmas orders by customer, supplier on-time, due state, zone humidity, expiry, revenue](docs/images/dashboard.png) |

## Try it: a morning at the warehouse

1. Open the [online demo](https://twelve-days.developer.iris-cloud.app/twelvedays/) and sign in as `demo` / `holiday-rush`, or your own install (below), where the sign-in fills in `SuperUser` / `SYS`. The scoreboard shows 216 of 216. Below it are the SCO KPIs and the baskets packed each day.
2. The day sheet under the chart opens on Fri 11 Dec (click any bar for another day). Its **Receive**, **Pick** and **Pack** tabs show the inbound to receive, the lots to pick zone by zone (first expiring first, never one with 21 days or less to go), and the orders to pack.
3. Open **Decisions**. These are the plan's Issues in SCO, each with the options SCO's issue analysis priced: what misses Christmas, and the days left to act. Pick how a call ended, add a note and record it. SCO's process writes the new date to the sales order and closes the Issue, and the plan runs again. **What changed in SCO** lists every date it wrote. **Undo** puts them back and opens the decision again.
4. Open **Humidity**. The recorded storm week pushes the receiving dock to 100%. The zones show which lots will get damp and when. Each damp zone is an SCO Issue.
5. Open **Notices**. Press **Send the sample supplier notice**: a UBL ship notice from Ribbon & Box Packaging says its shipment, due Thu 10 Dec, arrives Wed 16 Dec. SCO's shipment moves, the plan is made again, and the page shows what changed in SCO and which days the plan now packs from that delivery. **Undo** puts it back. Below are the ship notices sent to the stores; **XML** shows each one. On the plan's day sheet, **Ship notice** opens the one for that order.
6. Open **Print**. Pick the plan's sections and any of the IRIS BI dashboard's widgets, put them in order, then open the PDF for the warehouse floor.

## The four contest tasks

| Task | Where it lives in SCO | How to try it |
|---|---|---|
| **1. Supplier on-time KPI** | Cube `TwelveDaysSupplierDelivery` on `SC.Data.SupplyShipment`; Business KPI `SupplierOnTimeDelivery` with a supplier dimension | `GET /api/SC/scbi/v1/kpi/values/SupplierOnTimeDelivery?expandDimension=supplier`; Suppliers view; dashboard |
| **2. Next-expiring lot API** | `GET /api/twelvedays/v1/lots/next/{item}` reads `SC_Data.ProductInventory` | Lots view, or `curl -u SuperUser:SYS "http://localhost:52773/api/twelvedays/v1/lots/next/PART008?shipDate=2026-12-11"` |
| **3. Humidity alerts** | Weather service, process and operation added to `SC.Core.BP.SCDefaultProduction`; cube `TwelveDaysZoneHumidity`; KPIs `ZoneHumidityPeak`, `ZoneHoursAtRisk`; one `SC.Data.Issue` per damp zone | Humidity view, or `GET /api/twelvedays/v1/humidity`; `POST /api/twelvedays/v1/humidity/refresh` |
| **4. Warehouse dashboard** | IRIS BI dashboard `Twelve Days/Holiday Rush` (8 widgets) plus the web page; KPIs for expiring stock, late and past-due orders, revenue by basket, Christmas orders on the shelf | Links above |

**On-time, defined.** A delivered supply shipment is on time when it arrives on or before the day
asked for. The comparison is by day, not hour, because the warehouse receives by the day. Overall
1,381 of 1,667 shipments (83%) were on time. Golden Oven Bakery (64%) and Prairie Crunch Snacks (60%)
are the late ones.

**Next lot, defined.** First expiring first out. A lot can ship on day D only if it expires *after*
D + 21 days. With a ship date of 11 Dec, a lot expiring 1 Jan is too soon and one expiring 2 Jan
can ship. Every lot that expires sooner is listed with the reason it was skipped. Optional
parameters: `shipDate`, `minDays`, `quantity` (when given, the answer also says which lots to pick
to fill it) and `location`.

**Humidity, worked out.** Outdoor relative humidity in a winter storm is high (up to 100% in the
recorded week), but it says little about a warehouse: what matters is how much water the air carries
(its dew point) once it is warmed to each zone's own temperature. The plan computes that with the Magnus formula. A zone is at
risk when a stored lot sits above its own humidity limit for 3 hours or more. The weather comes from
a recorded storm week (default), or live from Open-Meteo with `WEATHER_MODE=live docker compose up -d`.
Weather data by [Open-Meteo.com](https://open-meteo.com/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

## Architecture

<p align="center"><img src="docs/images/architecture.svg" alt="Twelve Days architecture: the desk website calls the REST API; the packing plan reads SCO's orders and lots; Issue sync raises SCO Issues from the plan's decisions and the humidity check's damp zones; SCO's issue analysis prices the decision options and asks Sam through a Workflow task; the chosen option writes back to SCO" width="820"></p>

Twelve Days runs inside SCO's own IRIS instance, in its SC namespace. It reads SCO's data with SQL,
writes through SCO's own API, and adds its hosts to SCO's production. Blue arrows are calls into
SCO, red is SCO's analysis and Workflow round trip, dashed green is Sam's answer, grey is a read.

<details>
<summary><b>What each part does, and the SCO and IRIS features it uses</b></summary>

| Part | What happens | SCO and IRIS features used |
|---|---|---|
| Desk website | The plan, decisions, lots, humidity and print pages | IRIS web application |
| REST API | `/api/twelvedays/v1`: reads the plan, plans again, answers a decision | `%CSP.REST` |
| Packing plan | Simulates packing day by day from SCO's orders, lots, purchase orders and shipments, and finds the orders to pack early and re-promise | Embedded Python, SQL on `SC_Data` |
| Humidity check | Every hour, gets the forecast and works out the humidity in each warehouse zone and the lots at risk | Business service, process and operation in SCO's production |
| Issue sync | Raises, updates and closes SCO Issues so they match the latest plan, and asks SCO to analyse them | SCO Data API and issue actions, called in process |
| Decision options | Prices how each decision can end, then carries out the one Sam chose | BPL run by SCO's issue analysis, action scenarios |
| Workflow task | Waits for Sam's answer, from the Decisions page or the Workflow inbox | Interoperability Workflow, `completeissueworkflow` |
| KPIs and BI cubes | Eight Business KPIs and six cubes behind the dashboard *Holiday Rush* | SCO KPI API, IRIS BI |
| Forecast | A recorded storm week by default, or live from Open-Meteo | HTTP operation |
| Ship notices | OASIS UBL 2.1 DespatchAdvice documents: out to the stores from the plan, in from suppliers into SCO's shipments | Business services (file adapter and in process) and operations (file adapter) in SCO's production, SCO Data API |

</details>

## Quick start

You need:

- Docker (Docker Desktop, colima or Linux Docker) with about 6 GB of memory for containers;
- about 10 GB of free disk: the SCO image is 6.5 GB, and the Twelve Days image adds about 0.6 GB;
- internet access during the build, for the SCO image (the first build downloads it), the contest
  dataset from GitHub and two Python wheels from PyPI.

With colima, clone under your home folder, because colima shares only `$HOME` with its VM.

```bash
git clone https://github.com/yashwanth-3000/twelve-days.git
cd twelve-days
docker compose up -d --build
```

<details>
<summary><b>What the build does</b></summary>

The build takes 3-5 minutes once the SCO image is downloaded. It starts from the official SCO image
`containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`. Then it
does the rest in this order:

1. Fetches the contest dataset at a pinned commit and checks each file's checksum.
2. Loads the dataset into SCO.
3. Compiles the code and builds the plan, the cubes, the Business KPIs and the dashboard.
4. Adds the weather feed, the decision analysis process with its Workflow operation *Twelve Days
   Planner*, and the UBL ship notice services and operations (with their in and out folders) to SCO's
   production, and has SCO's *Queue Issue Analysis* look for work every 5 seconds.

</details>

When `docker compose ps` shows `twelve-days-sco` as healthy, open:

| What | Where (login `SuperUser` / `SYS`) |
|---|---|
| Twelve Days web page | http://localhost:52773/twelvedays/ |
| IRIS BI dashboard | http://localhost:52773/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Twelve%20Days/Holiday%20Rush.dashboard |
| Plan API | http://localhost:52773/api/twelvedays/v1/plan |
| Printable plan (PDF) | http://localhost:52773/api/twelvedays/v1/plan/sheet |
| SCO Issues (the plan's `PLAN-*` and the humidity `HUMIDITY-*`) | http://localhost:52773/api/SC/scdata/v1/issues |
| UBL ship notices, sent and received | http://localhost:52773/api/twelvedays/v1/ubl |

Ports 52773 and 1972 can be changed with `WEB_PORT=... SUPERSERVER_PORT=... docker compose up -d`.

<details>
<summary><b>If something goes wrong</b></summary>

| What you see | What to do |
|---|---|
| `port is already allocated` | Another IRIS uses 52773 or 1972: `WEB_PORT=52780 SUPERSERVER_PORT=1980 docker compose up -d --build`, then use port 52780 in the addresses above. |
| The build stops at the dataset or the Python wheels | The build needs GitHub and PyPI; check the network or proxy and run the same command again. |
| `no space left on device` | Free disk for Docker (`docker system df` shows what it uses); the build needs about 10 GB. |
| `twelve-days-sco` is not healthy after 5 minutes | `docker compose logs sco` shows the install output; the last lines name what failed. |
| The web page shows no decisions or humidity | The first forecast is read about a minute after the start; press **Re-plan** on the page, or wait a minute and reload. |
| Starting over | `docker compose down`, then `docker compose up -d --build`. The image holds all the data, so a new container starts from the snapshot morning again. |

</details>

### Check that it works

<details>
<summary><b>Run the checks yourself: 8 scripts, the same ones GitHub Actions runs on every push</b></summary>

Every number above is checked against an independent recomputation from the raw CSV files. That
recomputation reads the files directly, not SCO's tables. With the stack running (Python 3.9+,
standard library only, except `check_ubl.py`):

```bash
sh docker/fetch-dataset.sh ./dataset
python3 tests/check_lots_api.py dataset
python3 tests/check_humidity.py dataset
python3 tests/check_kpis.py dataset
python3 tests/check_plan.py dataset
python3 tests/check_web.py
python3 tests/check_bi_views.py dataset
python3 tests/check_decisions.py
pip install -r tests/requirements.txt   # xmlschema, for check_ubl.py only
python3 tests/check_ubl.py dataset
```

The checks write to SCO, as a user would: they plan again, refresh the forecast, answer three
decisions and undo every answer. Run them on a test instance, not on data you care about. They sign in as
`SuperUser` / `SYS`; set `IRIS_USER` and `IRIS_PASSWORD` to use another login. For an instance on
another address, give it after the dataset folder (`python3 tests/check_plan.py dataset http://localhost:52780`;
`check_web.py` and `check_decisions.py` take it as their only argument). `check_decisions.py` reads
each decision's priced options from SCO's own Issue API and works them out again from the plan. It
then answers a pack-early decision and a re-promise, reads the changed sales orders back from SCO,
undoes both answers and checks that every date is back. `check_ubl.py` validates the ship notices
against the official OASIS UBL 2.1 schemas. It downloads them once from docs.oasis-open.org, checks
them against a pinned checksum and keeps them outside the repository, in `~/.cache/twelve-days`
(`UBL_CACHE` sets another folder). Then it sends the sample supplier notice and a notice for a new
shipment, sends nine bad documents, and undoes both notices.

Every push runs the same steps on GitHub Actions (`.github/workflows/checks.yml`). It builds the web
pages, installs the app with `docker compose up` on SCO's community image, and runs every check above.

Each script prints one `PASS`/`FAIL` line per check and ends with `All checks passed`. The
checks cover: lots 30, humidity 32, KPIs 78, plan 48, web pages 71, BI views 26, decisions 126, UBL ship notices 130.

</details>

### Or install with IPM

The same application is an IPM package (`module.xml`), for an SCO Community Edition instance that
is already running. IPM is not preinstalled on the SCO image, so install it in `%SYS` first,
then point it at the community registry and map it to every namespace, `SC` included
(`enable -community` replaces the instance's IPM repository settings, so use it on an instance
without repositories of its own). Open a terminal on the instance, for example with
`docker exec -it <container> iris session IRIS -U %SYS`, then run:

```
set r=##class(%Net.HttpRequest).%New(),r.Server="pm.community.intersystems.com",r.SSLConfiguration="ISC.FeatureTracker.SSL.Config" do r.Get("/packages/zpm/latest/installer"),$system.OBJ.LoadStream(r.HttpResponse.Data,"c")
zpm "enable -community"
zn "SC"
zpm "install twelve-days"
do ##class(TwelveDays.Setup.Package).Wait()
```

<details>
<summary><b>Install from a clone, what the setup does, and how to remove it</b></summary>

From a clone, use `zpm "load /path/to/twelve-days"` in place of `zpm "install twelve-days"`; the
path is one the instance can read, for example a folder copied into the container with `docker cp`
or mounted with `-v /path/to/twelve-days:/path/to/twelve-days:ro`.
IPM compiles the classes and copies the files. Then a setup process does what the Docker build
does:

- adds the two pinned Python wheels;
- fetches and checks the contest dataset;
- loads it into SC, **replacing the SC data that is there**;
- builds the plan, cubes, KPIs and dashboard;
- adds the weather feed, the decision analysis process (with its Workflow operation and role) and the
  UBL ship notice hosts to SCO's production, and makes their folders under the instance's `mgr`
  directory (`twelvedays/ubl/in`, `in/done`, `out`).

The setup runs in its own process because IPM keeps the locks of an install until the whole
install ends. `Wait()` prints its log and ends with `Twelve Days: ready`. There is no replay
container next to an IPM install, so the storm week is replayed from the package's own
`weather-replay` folder.

On a brand-new SCO container, sign in to the Management Portal once first: the image's `SuperUser`
must change its password at the first login, and until then the REST API and the checks get `401`.
The checks sign in as `SuperUser` / `SYS` unless `IRIS_USER` and `IRIS_PASSWORD` say otherwise.

To verify: `zpm "list"` shows `twelve-days 1.1.1`, the web page opens at `/twelvedays/`,
and the checks above pass when given the instance's address, for example
`python3 tests/check_plan.py dataset http://localhost:52773`.

To remove it: `zpm "uninstall twelve-days"`. It takes out what the setup added to SCO (the weather
and UBL items, the decision analysis process and the *Twelve Days Planner* Workflow operation and role in the
production, the web applications and roles, the demo login and its reset task, the KPI definitions, the
dashboard, pivots and colour lists, the cube data, the plan's own tables) and puts SCO's *Queue Issue
Analysis* interval back. It keeps the SCO Issues the plan raised and SCO's tables, including any dates
changed by answered decisions: undo those first if you want them back.

</details>

### Or host it on Developer Cloud

<details>
<summary><b>The project settings, and what the init method locks down</b></summary>

[Developer Cloud](https://cloud.sandbox.developer.intersystems.com/) builds the `Dockerfile` in this
repository as one container, so the online demo is the same image as the Docker install. Create a
project from this repository with:

| Setting | Value |
|---|---|
| IRIS init method | `SC:##class(TwelveDays.Setup.Demo).Run()` |
| Variable `ADMIN_PASSWORD` | a password of your own for SuperUser (left unset, it becomes a random one) |
| Variable `DEMO_PASSWORD` | optional; the demo login is `demo` / `holiday-rush` by default |

The init method makes the container safe to put online:

- SuperUser, _SYSTEM and Admin lose the image's default password.
- The `demo` login reads SCO through SCO's read-only API role (`SC_SC_API_RO`) and the IRIS BI
  dashboard. It changes nothing in SCO except through the Twelve Days API: answer a decision or
  undo the answer, close a humidity alert, plan again, refresh the forecast, send a supplier ship notice or undo it. It cannot delete or edit SCO's data, Issues or KPI definitions,
  and of the Management Portal it opens only the dashboards. The sign-in card shows this login
  and fills it in.
- The storm week is replayed in process, since there is no replay container next to it, and the
  first forecast and plan run as soon as the container starts.
- Every 30 minutes the answers given more than 30 minutes earlier are undone: their dates are put
  back and the decisions opened again. What supplier ship notices changed in SCO more than 30 minutes
  earlier is put back too, and the shipments and lines they created are deleted. The next visitor
  starts from the same morning.

</details>

## The plan and its decisions

`TwelveDays.Plan.Packing` (Embedded Python) plans every open basket day by day from the snapshot day.

- **Measured, not assumed.**
  - Trip to the store: 4 days, the longest any delivered sales shipment took.
  - Packing capacity: 295 baskets a day, the median shipped per day.
  - Each supplier's worst lateness, from its delivery history.
- **Stock.** Lots are used first expiring first out, only with more than 21 days left on the packing day. Then inbound is used in the order it is expected. A basket is packed only when every part is there.
- **Decisions are priced by re-running the same plan.**
  - *Pack early:* a Christmas order packed on the last day its trip still arrives.
  - *Re-promise:* an order promised after Christmas that the plan gets there in time.
  - *Chase:* inbound that a Christmas basket waits for and that would be too late if its supplier were as late as it has ever been.

<details>
<summary><b>How the decisions are kept in SCO and answered there, and the API</b></summary>

- **SCO Issues.** Decisions become `PLAN-*` Issues. They are kept in step with each new plan: raised when needed, updated only when something changed, closed with a note when no longer needed. An Issue a person closed stays closed.
- **Answers, through SCO's issue analysis** (`TwelveDays.BP.DecisionAnalysis`, `TwelveDays.Plan.Options`).
  Each `PLAN-*` Issue names this business process as its `processName`. Whenever a decision is raised,
  changed or opened again, the plan asks SCO to analyse it (`scbi` `runissueanalysis`). The process
  fills SCO's analysis (root cause, impact, recommendation) and adds one SCO action scenario per way
  the decision can end:

  | Decision | A (recommended) | B |
  |---|---|---|
  | `PLAN-EARLY-{order}` | *Customer takes it early*: the sales order's `requestedShipDate` moves to the pack day | *Customer keeps the date*: nothing changes |
  | `PLAN-REPROMISE-{customer}` | *Re-promised*: each order's `committedDeliveryDate` moves to the day it is on the shelf | *Promise left as it is* |
  | `PLAN-CHASE-{receipt}` | *Confirmed on time* | *It will be late*: the shipment's `estimatedTimeOfArrival` (or the purchase order's `requestedDeliveryDate`) moves back by the supplier's worst lateness |

  Cost is the value of Christmas orders that miss Christmas (or, for a re-promise, stay promised
  after Christmas). Time is the days left to act. The process then waits for Sam as an
  Interoperability Workflow task. The task goes to the role *Twelve Days Planner*, so it also shows
  in IRIS's Workflow inbox (User Portal, `/csp/sc/_DeepSee.UserPortal.Workflow.zen`), where Sam can
  answer it with the A or B button. Answering it (`POST /decisions/{uid}/decide`, which
  completes the task through SCO's `completeissueworkflow`) runs the rest of the process. It writes
  the change through SCO's data API, records each changed field in
  `TwelveDays.Data.DecisionChange`, and SCO closes the Issue with Sam's note. The plan is then made
  again on the changed data. Undo (`POST /decisions/{uid}/undo`) writes the old dates back, reopens
  the Issue, and SCO prices it again.
- **Re-planning.** The plan runs again after every hourly weather refresh, or with `POST /api/twelvedays/v1/plan/refresh`.

| API | Returns |
|---|---|
| `GET /api/twelvedays/v1/plan?outcome=&customer=` | scoreboard, days, every open order with its pack and shelf day, the inbound that Christmas baskets wait for, decisions |
| `GET /api/twelvedays/v1/plan/day/{YYYY-MM-DD}` | the day sheet: what to receive, pick (by zone and lot) and pack |
| `GET /api/twelvedays/v1/plan/sheet?sections=&from=&days=` | the printable plan as PDF; sections are `scoreboard`, `decisions`, `humidity`, `days` and `widget:{name}` for a dashboard widget, in the order given |
| `GET /api/twelvedays/v1/plan/sheet/widgets` | the IRIS BI dashboard widgets the PDF can print |
| `POST /api/twelvedays/v1/plan/refresh` | plans again and brings the Issues in step |
| `GET /api/twelvedays/v1/decisions` | every plan decision with SCO's latest analysis of it (its priced options) and the answer given, with each date it changed |
| `POST /api/twelvedays/v1/decisions/{PLAN-…}/decide` | `{"option": "A", "comment": "..."}` answers the decision's workflow task in SCO; `202`, and SCO closes the Issue a few seconds later. `409` while SCO is still pricing it, `400` for an option it did not offer |
| `POST /api/twelvedays/v1/decisions/{PLAN-…}/undo` | puts back every date the answer changed in SCO and opens the decision again |
| `POST /api/twelvedays/v1/decisions/{HUMIDITY-…}/close` | closes a humidity alert in SCO with a note (`{"comment": "..."}`). A `PLAN-*` decision answers `409`: it is closed by answering it |
| `GET /api/twelvedays/v1/kpi/{name}?expandDimension=` | one of the app's Business KPIs: its definition and values, from SCO's KPI API |

</details>

## Ship notices: OASIS UBL 2.1 in and out

Stores and suppliers speak to the warehouse in OASIS UBL 2.1, the open standard for business documents.
Twelve Days uses its advance ship notice, the **DespatchAdvice**, both ways. Every document goes through
SCO's production, so each one shows in Visual Trace. Each is kept in `TwelveDays.Data.UBLMessage`
(direction, type, id, party, order, status, note, the XML). The documents use the UBL 2.1 namespaces,
`UBLVersionID` 2.1 and the schema's element order, and `check_ubl.py` validates them against OASIS's
own XSDs.

<details>
<summary><b>How the notices are built and read, the sample notice, and the API</b></summary>

**Out: the warehouse tells a store what is coming** (`TwelveDays.UBL.Outbound`).

- The despatching party is the CrunchCo warehouse, the receiving party is the store, and the order
  reference is the SCO sales order.
- Each order line is a despatch line with its baskets (`DeliveredQuantity`), the order line it
  fills, and the basket (name and item id).
- Each part in the basket is an `ItemInstance` with the lot it is picked from: its lot number and
  expiry date. The lots come from the plan's first-expiring-first picks.
- The shipment gives the planned despatch day and the day the order is on the shelf.
- After every plan, the notices for the orders despatched on its first day go to
  `TwelveDays.UBL.StoreNoticeOperation`, which writes each one to the out folder. That is 113 orders
  on Fri 11 Dec. A notice is sent again only when its content changed.

**In: a supplier tells the warehouse what is coming** (`TwelveDays.UBL.Inbound`).

- A DespatchAdvice dropped in the in folder (`TwelveDays.UBL.FileService`) or posted to
  `POST /api/twelvedays/v1/ubl` goes to the same operation, `TwelveDays.UBL.SupplierNoticeOperation`.
- The notice is checked against SCO first: the supplier, the warehouse, the open purchase order and
  its lines, the part on each line, and that no line ships more than is left on the order. A notice
  that fails is kept as rejected, with the reason, and the API answers 400.
- Otherwise it creates the SCO supply shipment and its lines, or updates the shipment it names (its
  `estimatedTimeOfArrival` and quantities), through SCO's data API. The plan is then made again.
  The answer says what changed in SCO and in the plan: the days the plan packs from that delivery,
  and every order whose pack or shelf day moved.
- Every field changed and every object created is kept in `TwelveDays.Data.UBLChange`.
  Undo (`POST /ubl/{id}/undo`) and the online demo's reset use it to put SCO back, and they delete
  what a notice created.
- The sample, [data/ubl/supplier-despatch-advice.xml](data/ubl/supplier-despatch-advice.xml), is made
  up for this project for a real open purchase order in the contest data. Ribbon & Box Packaging says
  shipment `190f9f52`, due Thu 10 Dec, left on Mon 14 Dec and arrives Wed 16 Dec. It also says the
  peppermint bark still open on that order travels with it. Sent, it moves the shipment's arrival in
  SCO and adds a shipment line for the bark. Before, the plan packed that delivery's 150 candy canes
  from Fri 11 Dec to Sun 20 Dec and its 250 cookies from Tue 29 Dec. After, it takes them from stock
  and other deliveries instead. No order moves: CrunchCo has enough of every part around those days,
  so all 216 Christmas orders are still on the shelf in time. The page shows this part by part.

| API | Returns |
|---|---|
| `GET /api/twelvedays/v1/ubl?direction=in\|out` | the ship notices received and sent, newest first, each with its status and what it did |
| `GET /api/twelvedays/v1/ubl/{id}` | one notice's XML, as sent or received |
| `GET /api/twelvedays/v1/ubl/despatch-advice/{order}` | the DespatchAdvice for any planned sales order, built from the plan as it stands |
| `POST /api/twelvedays/v1/ubl` | a supplier's DespatchAdvice as the body (`application/xml`); `200` with what changed in SCO and the plan, `400` with the reason when it is rejected |
| `POST /api/twelvedays/v1/ubl/{id}/undo` | puts back what the notice changed in SCO and plans again |
| `GET /api/twelvedays/v1/ubl/sample` | the bundled sample supplier notice |

</details>

## Bonus points

| Bonus Title | Proof | Added |
|---|---|---|
| Complete the Survey | Submitted on 16 Dec 2026. | + |
| Build Your Own Dataset | `data/`: warehouse zones and their winter temperatures, a humidity limit per part, and the zone of every lot. Made up for this project and labelled as ours; see [data/README.md](data/README.md). Also `weather-replay/`: a recorded storm week (Open-Meteo archive for Harrisburg PA, 16-22 Dec 2025, CC BY 4.0). | + |
| Docker Container Usage | One `docker compose up -d --build` from a clean clone. The dataset is fetched at a pinned commit and checksum-verified, not committed. | + |
| IPM Package Deployment | `module.xml`: `zpm "install twelve-days"` installs the whole application into SCO's SC namespace: classes, web page, REST API, cubes, KPIs, dashboard, production hosts and the dataset. Tested on a fresh SCO 1.7.3 container with IPM 0.10.11, where every check passes. | + |
| Online Demo | [twelve-days.developer.iris-cloud.app/twelvedays/](https://twelve-days.developer.iris-cloud.app/twelvedays/) on InterSystems Developer Cloud, built from this repository's `main`. Sign in as `demo` / `holiday-rush`; visitors' answers are undone every 30 minutes. | + |
| Embedded Python | The packing planner, humidity physics, Issue sync, the decision options and their write-back, the UBL documents and the PDF are all `[Language = python]` methods running inside IRIS. | + |
| Business Intelligence Visualization | IRIS BI: six cubes, eight SCO Business KPIs and the dashboard *Holiday Rush*. Tableau: eight SQL views in the schema `TwelveDays_BI` (supplier shipments, the orders that wait on each inbound, the plan, the chase list, decisions, lots, zone humidity, packing days), read live over JDBC with the driver inside the SCO image, and the Tableau workbook [bi/twelve-days.twb](bi/twelve-days.twb): pick a supplier, see its late shipments and the Christmas orders that wait on it, decide whom to call ([bi/README.md](bi/README.md)). | + |
| Implement InterSystems Community Idea | [DP-I-165](https://ideas.intersystems.com/ideas/DP-I-165), OASIS UBL integration example. Standard UBL 2.1 DespatchAdvice documents flow in and out through SCO's Interoperability production and read and change SCO's data. Out: every store gets an advance ship notice for each order the plan despatches, with each basket's lots and expiry dates and the day it is on the shelf (a file operation). In: a supplier's notice, from a watched folder or `POST /api/twelvedays/v1/ubl`, creates or updates SCO's supply shipment and its lines and plans again. Sam sees a late delivery in the plan as soon as the supplier says so, without retyping it, and Undo puts it back. Every document is checked against the official OASIS UBL 2.1 schemas by `tests/check_ubl.py`. Try it on the **Notices** page: *Send the sample supplier notice*. See [Ship notices](#ship-notices-oasis-ubl-21-in-and-out). | + |
| Find a bug in Supply Chain Orchestrator (first) | [sco-bug-reports#77](https://github.com/intersystems-community/sco-bug-reports/issues/77): issue analysis fails for an Issue whose uid is longer than 50 characters. `SC.Data.Issue.uid` allows 256, but `issueId` in `RunIssueAnalysisRequest`, `IssueAnalysisRequest` and `IssueContext` holds 50, so `runissueanalysis` answers 201 and the run then fails. Found when the plan's pack-early Issues (`PLAN-SHIPEARLY-` and an order's UUID, 51 characters) could not be analysed; they are now `PLAN-EARLY-`. | + |
| Find a bug in Supply Chain Orchestrator (second) | [sco-bug-reports#79](https://github.com/intersystems-community/sco-bug-reports/issues/79): the Data API reopens a closed Issue with PATCH or PUT, although `closeissue` says a closed Issue allows no further update; after PATCH the open Issue still carries the close's `resolutionType` and `resolutionNote`, after PUT they are gone. Found while keeping the plan's Issues in step: the sync reopens only Issues it closed itself, never one a person closed. | + |
| First Article on Developer Community | [From a plan to a decision Sam can answer: issue analysis and Workflow in InterSystems Supply Chain Orchestrator](https://community.intersystems.com/post/plan-decision-sam-can-answer-issue-analysis-and-workflow-intersystems-supply-chain) | + |
| Second Article On DC | [A winter storm, a cold warehouse and damp candy canes: humidity alerts in InterSystems Supply Chain Orchestrator](https://community.intersystems.com/post/winter-storm-cold-warehouse-and-damp-candy-canes-humidity-alerts-intersystems-supply-chain) | + |
| Video | [Twelve Days: a Christmas packing plan on InterSystems Supply Chain Orchestrator](https://youtu.be/hdwEjMXwtAQ) (4:38): Sam's Monday morning, from the packing plan to the decision recorded in SCO and undone again. | + |

## Project layout

<details>
<summary><b>Where everything is</b></summary>

```
src/cls/TwelveDays/   ObjectScript and Embedded Python classes
  API/                the REST API at /api/twelvedays/v1
  Plan/               packing planner, decisions and their options, report, printable sheet
  BP/                 the business process SCO's issue analysis runs on every plan decision
  Lots/  Humidity/    next-lot picker; zone humidity and Issues
  Orders/             where each sales order stands (due, late for Christmas)
  Weather/            production hosts: poll service, forecast operation, process
  UBL/                OASIS UBL 2.1 ship notices: build and read them, the services and operations that carry them
  Cube/               IRIS BI cubes behind the Business KPIs
  BI/                 SQL views for Tableau (schema TwelveDays_BI)
  Data/               the plan's own tables, zones, humidity limits, weather hours, the record of every date an answer changed, and the UBL notices with what each changed
  Web/                serves the built web pages at /twelvedays/
  Util/               SCO API calls in process, dates, name lookups
  Setup/              installer (Docker build and IPM), web apps, online demo, uninstall
kpi/  dfi/            Business KPI definitions; IRIS BI pivots and dashboard
data/                 our own dataset (see data/README.md), and a sample supplier ship notice in data/ubl
tools/                the script that made data/lot-zones.csv
Dockerfile  docker/   the image: dataset fetch with checksums, Python wheels, install script
docker-compose.yml    SCO and the weather replay service
module.xml            the IPM package
weather-replay/       recorded storm week and the small service that replays it
web/                  the web pages, built and ready to serve (IRIS serves them; no Node needed)
site/                 their Next.js source: cd site && npm install && npm run build writes web/
bi/                   the Tableau workbook and how to connect it
docs/images/          the logo and the screenshots in this README
tests/                checks against the raw CSV files and the OASIS UBL 2.1 schemas
```

</details>

## Known limits

- The planner works at day level with one warehouse (LOC-WARE-001), which is the only one in the data.
- Inbound receipts carry no lot or expiry date in the data, so inbound stock is treated as fresh. A supplier's UBL notice can carry lots and expiry dates; they are kept with the notice, but SCO's shipment lines have no field for them, so the plan still treats that stock as fresh.
- One supplier notice covers one purchase order. Ship notices to the stores are written to a folder; sending them on (AS2, Peppol) is left to the store's own channel.
- SCO 1.7.3 does not evaluate Business KPI thresholds. The web page applies each KPI's own watching and warning thresholds when it shows a status.

## License

MIT
