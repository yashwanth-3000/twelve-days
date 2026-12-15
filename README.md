# Twelve Days

**The packing plan for the run-up to Christmas, built on InterSystems Supply Chain Orchestrator.**

**TL;DR** Twelve Days plans every open basket order day by day from SCO's own data. It finds that all
216 orders wanted by Christmas Eve can reach the shelf in time if 12 are packed early and 82 promises
are corrected, and it puts those decisions into SCO as Issues. A live weather forecast becomes a
humidity risk per warehouse zone, also as SCO Issues. One `docker compose up -d --build` installs it all.

CrunchCo ships holiday gift baskets to 10 store customers. Twelve Days reads its orders, inventory lots,
purchase orders and shipments from SCO and plans, day by day, when every open basket can be
packed and when its order reaches the store shelf. Then it gives Sam, the warehouse manager, the
few decisions that get every Christmas order there in time, as SCO Issues to work through.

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

- **A plan, not a dashboard.** It simulates packing day by day (capacity, inbound receipts, 4-day
  trip to the store) and says which order lands when, not only which order is late.
- **Decisions you can act on, kept in step.** Each re-plan updates the Issues it raised. An Issue a
  person closed stays closed, with their note, even when the plan would raise it again.
- **Stress-tested.** The same plan is re-run with every supplier as late as it has ever been, and
  with the damp lots thrown away, so "216" is a tested number.
- **Weather inside the warehouse.** The outdoor dew point gives the relative humidity in each zone
  at that zone's own temperature. A lot is at risk only when its zone stays above the part's limit
  for 3 hours in a row.

![Plan view: 216 of 216 Christmas orders on the shelf in time with today's decisions, and SCO's KPIs with their status and targets](docs/images/plan.png)

| Today's decisions, as SCO Issues | Next lot to ship, and why sooner lots were skipped |
|---|---|
| ![Decisions view: Pack early, one card per order, with a note field and Mark done](docs/images/decisions.png) | ![Lots view: lot PART004-20270104-01 ships; five lots that expire sooner are listed with the reason](docs/images/lots.png) |
| **Warehouse humidity by zone** | **IRIS BI dashboard** |
| ![Humidity view: forecast humidity per zone over four days, and the lots above their limit in each zone](docs/images/humidity.png) | ![IRIS BI dashboard Holiday Rush: Christmas orders by customer, supplier on-time, due state, zone humidity, expiry, revenue](docs/images/dashboard.png) |

## Quick start

You need Docker (Docker Desktop, colima or Linux Docker) and about 6 GB of free memory. With
colima, clone under your home folder, because colima shares only `$HOME` with its VM.

```bash
git clone https://github.com/yashwanth-3000/twelve-days.git
cd twelve-days
docker compose up -d --build
```

The build takes 3-5 minutes. It starts from the official SCO image
`containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3`. Then it
does the rest in this order:

1. Fetches the contest dataset at a pinned commit and checks each file's checksum.
2. Loads the dataset into SCO.
3. Compiles the code and builds the plan, the cubes, the Business KPIs and the dashboard.
4. Adds the weather feed to SCO's production.

When `docker compose ps` shows `twelve-days-sco` as healthy, open:

| What | Where (login `SuperUser` / `SYS`) |
|---|---|
| Twelve Days web page | http://localhost:52773/twelvedays/ |
| IRIS BI dashboard | http://localhost:52773/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=Twelve%20Days/Holiday%20Rush.dashboard |
| Plan API | http://localhost:52773/api/twelvedays/v1/plan |
| Printable plan (PDF) | http://localhost:52773/api/twelvedays/v1/plan/sheet |
| SCO Issues raised by the plan | http://localhost:52773/api/SC/scdata/v1/issues |

Ports 52773 and 1972 can be changed with `WEB_PORT=... SUPERSERVER_PORT=... docker compose up -d`.

### Check that it works

Every number above is checked against an independent recomputation from the raw CSV files. That
recomputation reads the files directly, not SCO's tables. With the stack running (Python 3.9+,
standard library only):

```bash
sh docker/fetch-dataset.sh ./dataset
python3 tests/check_lots_api.py dataset
python3 tests/check_humidity.py dataset
python3 tests/check_kpis.py dataset
python3 tests/check_plan.py dataset
python3 tests/check_web.py
python3 tests/check_bi_views.py dataset
```

The checks write to SCO, as a user would: they plan again, refresh the forecast, and close and
reopen one Issue. Run them on a test instance, not on data you care about.

Each script prints one `PASS`/`FAIL` line per check and ends with `All checks passed`. The
checks cover: lots 30, humidity 31, KPIs 78, plan 38, web pages 65, BI views 26.

### Or install with IPM

The same application is an IPM package (`module.xml`), for an SCO Community Edition instance that
is already running. IPM is not preinstalled on the SCO image, so install it in `%SYS` first and
map it to `SC`. Open a terminal on the instance, for example with
`docker exec -it <container> iris session IRIS -U %SYS`, then run:

```
set r=##class(%Net.HttpRequest).%New(),r.Server="pm.community.intersystems.com",r.SSLConfiguration="ISC.FeatureTracker.SSL.Config" do r.Get("/packages/zpm/latest/installer"),$system.OBJ.LoadStream(r.HttpResponse.Data,"c")
zpm "enable -map -ns SC"
zn "SC"
zpm "install twelve-days"
do ##class(TwelveDays.Setup.Package).Wait()
```

From a clone, use `zpm "load /path/to/twelve-days"` in place of `zpm "install twelve-days"`.
IPM compiles the classes and copies the files. Then a setup process does what the Docker build
does:

- adds the two pinned Python wheels;
- fetches and checks the contest dataset;
- loads it into SC, **replacing the SC data that is there**;
- builds the plan, cubes, KPIs and dashboard;
- adds the weather feed to SCO's production.

The setup runs in its own process because IPM keeps the locks of an install until the whole
install ends. `Wait()` prints its log and ends with `Twelve Days: ready`. There is no replay
container next to an IPM install, so the storm week is replayed from the package's own
`weather-replay` folder.

To verify: `zpm "list"` shows `twelve-days 1.0.0`, the web page opens at `/twelvedays/`,
and the checks above pass when given the instance's address as a second argument, for example
`python3 tests/check_plan.py dataset http://localhost:52773`.

### Or host it on Developer Cloud

[Developer Cloud](https://cloud.sandbox.developer.intersystems.com/) builds the `Dockerfile` in this
repository as one container, so the online demo is the same image as the Docker install. Create a
project from this repository with:

| Setting | Value |
|---|---|
| IRIS init method | `SC:##class(TwelveDays.Setup.Demo).Run()` |
| Variable `ADMIN_PASSWORD` | a password of your own for SuperUser (left unset, it becomes a random one) |
| Variable `DEMO_PASSWORD` | optional; the demo login is `demo` / `holiday-rush` by default |

The init method makes the container safe to put online: SuperUser, _SYSTEM and Admin lose the
image's default password; the `demo` login has only SCO's API roles (`SC_SC_API_CRUD`,
`SC_SC_API_Analytics`), so it can use every page, mark decisions done included, but cannot open
the Management Portal; the storm week is replayed in process, since there is no replay container
next to it; and every 30 minutes the decisions marked done by hand more than 30 minutes earlier are
opened again, so the next visitor starts from the same morning.

## Try it: a morning at the warehouse

1. Open the **web page** and sign in. The scoreboard shows 216 of 216. Below it are the SCO KPIs and the baskets packed each day.
2. Click **Fri 11 Dec** on the chart. The day sheet shows the inbound to receive, the lots to pick zone by zone (first expiring first, never one with 21 days or less to go), and the orders to pack.
3. Open **Decisions**. These are the plan's Issues, read straight from SCO. Mark one done with a note: it is closed in SCO. Press **Re-plan**: the plan runs again from SCO's data and the Issue stays closed.
4. Open **Humidity**. The recorded storm week pushes the receiving dock to 100%. The zones show which lots will get damp and when. Each damp zone is an SCO Issue.
5. Open **Print**. Pick the sections and their order, then open the PDF for the warehouse floor.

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

**Humidity, worked out.** Winter air outside is nearly always above 85% relative humidity, so that
number alone says little. What matters is how much water the air carries (its dew point) once it is
warmed to each zone's own temperature. The plan computes that with the Magnus formula. A zone is at
risk when a stored lot sits above its own humidity limit for 3 hours or more. The weather comes from
a recorded storm week (default), or live from Open-Meteo with `WEATHER_MODE=live docker compose up -d`.
Weather data by [Open-Meteo.com](https://open-meteo.com/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).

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
- **SCO Issues.** Decisions become `PLAN-*` Issues. They are kept in step with each new plan: raised when needed, updated only when something changed, closed with a note when no longer needed. An Issue a person closed stays closed.
- **Re-planning.** The plan runs again after every hourly weather refresh, or with `POST /api/twelvedays/v1/plan/refresh`.

| API | Returns |
|---|---|
| `GET /api/twelvedays/v1/plan?outcome=&customer=` | scoreboard, days, every open order with its pack and shelf day, the inbound that Christmas baskets wait for, decisions |
| `GET /api/twelvedays/v1/plan/day/{YYYY-MM-DD}` | the day sheet: what to receive, pick (by zone and lot) and pack |
| `GET /api/twelvedays/v1/plan/sheet?sections=&from=&days=` | the printable plan as PDF |
| `POST /api/twelvedays/v1/plan/refresh` | plans again and brings the Issues in step |

## Bonus points

| Bonus Title | Proof | Added |
|---|---|---|
| Complete the Survey | | |
| Build Your Own Dataset | `data/`: warehouse zones and their winter temperatures, a humidity limit per part, and the zone of every lot. Made up for this project and labelled as ours; see [data/README.md](data/README.md). Also `weather-replay/`: a recorded storm week (Open-Meteo archive for Harrisburg PA, 16-22 Dec 2025, CC BY 4.0). | + |
| Docker Container Usage | One `docker compose up -d --build` from a clean clone. The dataset is fetched at a pinned commit and checksum-verified, not committed. | + |
| IPM Package Deployment | `module.xml`: `zpm "install twelve-days"` installs the whole application into SCO's SC namespace: classes, web page, REST API, cubes, KPIs, dashboard, production hosts and the dataset. Tested on a fresh SCO 1.7.3 container with IPM 0.10.11, where every check passes. | + |
| Online Demo | | |
| Embedded Python | The packing planner, humidity physics, Issue sync and PDF are all `[Language = python]` methods running inside IRIS. | + |
| Business Intelligence Visualization | IRIS BI: six cubes, eight SCO Business KPIs and the dashboard *Holiday Rush*. Tableau: SQL views in the schema `TwelveDays_BI` (supplier shipments, the orders that wait on each inbound, plan, decisions, lots, zone humidity), read live over JDBC with the driver inside the SCO image, and the Tableau workbook [bi/twelve-days.twb](bi/twelve-days.twb): pick a supplier, see its late shipments and the Christmas orders that wait on it, decide whom to call ([bi/README.md](bi/README.md)). | + |
| Implement InterSystems Community Idea | [DPI-I-282](https://ideas.intersystems.com/ideas/DPI-I-282), "organize widgets on a list, then print". The Print view lets the reader pick the plan's sections and their order, then builds a PDF for the warehouse floor (fpdf2, inside IRIS). | + |
| Find a bug in Supply Chain Orchestrator (first) | | |
| Find a bug in Supply Chain Orchestrator (second) | | |
| First Article on Developer Community | | |
| Second Article On DC | | |
| Video | | |

## Project layout

```
src/cls/TwelveDays/   ObjectScript and Embedded Python classes
  Plan/               packing planner, decisions, report, printable sheet
  Lots/  Humidity/    next-lot picker; zone humidity and Issues
  Weather/            production hosts: poll service, forecast operation, process
  Cube/               IRIS BI cubes behind the Business KPIs
  BI/                 SQL views for Tableau (schema TwelveDays_BI)
  Setup/              installer run at image build time
kpi/  dfi/            Business KPI definitions; IRIS BI pivots and dashboard
data/                 our own dataset (see data/README.md)
weather-replay/       recorded storm week and the small service that replays it
web/                  the web pages, built and ready to serve (IRIS serves them; no Node needed)
site/                 their Next.js source: cd site && npm install && npm run build writes web/
bi/                   the Tableau workbook and how to connect it
docs/images/           the screenshots in this README
tests/                checks against the raw CSV files
```

## Known limits

- The planner works at day level with one warehouse (LOC-WARE-001), which is the only one in the data.
- Inbound receipts carry no lot or expiry date in the data, so inbound stock is treated as fresh.
- SCO 1.7.3 does not evaluate Business KPI thresholds. The web page applies each KPI's own watching and warning thresholds when it shows a status.

## License

MIT
