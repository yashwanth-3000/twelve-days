# Twelve Days in Tableau

Twelve Days publishes its plan and SCO's own data as SQL views in the schema `TwelveDays_BI`.
They are made for a BI tool: one flat table per question, readable column names, real dates and
no internal codes. Tableau Desktop reads them live over JDBC with the driver that ships inside the
SCO image.

The report this is for: **Sam picks a supplier, sees its late shipments and the store orders that
wait for its inbound, and decides whom to call** (the supplier to chase, or the store to give a new
date).

## Connect Tableau Desktop

1. Start Twelve Days (`docker compose up -d --build`, see the main README). The superserver port 1972
   is published by `docker-compose.yml`.
2. Copy the InterSystems JDBC driver out of the running container into Tableau's driver folder.

   macOS:
   ```bash
   mkdir -p ~/Library/Tableau/Drivers
   docker cp twelve-days-sco:/usr/irissys/dev/java/lib/1.8/intersystems-jdbc-3.10.5.jar ~/Library/Tableau/Drivers/
   ```
   Windows (PowerShell):
   ```powershell
   docker cp twelve-days-sco:/usr/irissys/dev/java/lib/1.8/intersystems-jdbc-3.10.5.jar "C:\Program Files\Tableau\Drivers\"
   ```

   Then start (or restart) Tableau Desktop.
3. **Connect > To a Server > Other Databases (JDBC)**, and fill in:

   | Field | Value |
   |---|---|
   | URL | `jdbc:IRIS://localhost:1972/SC` |
   | Dialect | SQL92 (Generic SQL-92) |
   | Username / Password | `SuperUser` / `SYS` (or your own SCO login) |

4. Pick the schema `TwelveDays_BI` and drag in the views below. A live connection follows every
   re-plan; an extract keeps a copy that opens without the server.

Or skip steps 3 and 4: open [`twelve-days.twb`](twelve-days.twb), the finished report, and enter
the password when Tableau asks for it.

The driver registers `com.intersystems.jdbc.IRISDriver`, and Tableau finds it from the `jdbc:IRIS`
prefix of the URL. Tableau calls this connector "limited support": it is generic JDBC, not a named
InterSystems connector.

**Dates on a computer east of UTC (Europe, Asia, Australia).** The views return real SQL dates, and the
driver hands each one to Java as midnight of that day in the computer's time zone, as JDBC asks.
Tableau's generic JDBC connector then reads that moment in UTC, so east of UTC every date shows one
day early (11 Dec 2026 becomes 10 Dec 2026 in India, UTC+5:30); in the Americas and in UTC the dates
are right. Start Tableau in UTC to see the dates as SCO holds them:

```bash
TZ=UTC "/Applications/Tableau Desktop 2026.3.app/Contents/MacOS/Tableau" &
```

On Windows, set the computer's time zone to UTC while you use the report.

## The views

| View | One row per | Columns |
|---|---|---|
| `SupplierShipments` | supply shipment (1,777) | ShipmentId, SupplierId, Supplier, Status, RequestedDay, EstimatedDay, ArrivedDay, Outcome (`On time`, `Late`, `In transit`), DaysLate, Units, ShipmentValue |
| `OrderInbound` | open store order and an inbound it waits for (1,250) | SalesOrderId, CustomerId, Customer, WantedByChristmas, InboundKind (`Supply shipment`, `Purchase order`), InboundId, SupplierId, Supplier, Expected |
| `PlanOrders` | open store order (504) | SalesOrderId, CustomerId, Customer, Baskets, OrderValue, RequestedDelivery, CommittedDelivery, WantedByChristmas, Outcome, PackDay, OnShelf, DecidedPackDay, DecidedOnShelf, Repromise |
| `ChaseList` | inbound Christmas baskets wait for | InboundId, InboundKind, SupplierId, Supplier, Parts, Expected, NeededBy, Overdue, WorstSlipDays, OrdersAtRisk, ValueAtRisk |
| `Decisions` | plan decision (SCO Issue `PLAN-*`) | IssueId, Decision (`Pack early`, `Re-promise`, `Chase`), CustomerId, Customer, SalesOrderId, SupplierId, Supplier, Description, Severity, Urgency, Status, Raised, Closed, Note |
| `Lots` | inventory lot (120) | LotUid, LotNumber, PartId, Part, Zone, Quantity, Value, Expires, LastShipDay |
| `ZoneHumidity` | warehouse zone and forecast hour | Zone, ZoneName, ForecastHour, Humidity, LotsAtRisk |
| `PackingDays` | packing day in the plan | PackDay, Baskets, ChristmasBaskets, Capacity |

Definitions are the app's own:

- **On time** means the shipment arrived on or before the requested day, compared by day, as in
  the `SupplierOnTimeDelivery` KPI.
- **ShipmentValue** is units times the part's cost, because the dataset leaves shipment line
  values empty.
- **LastShipDay** is 22 days before expiry: a lot ships on day D only if it expires after D + 21.
- **Customer and Supplier in `Decisions`** come from the object each SCO Issue names
  (`impactedObjectType`, `impactedObjectId`): the store for a re-promise, the store order for packing
  early, the shipment or purchase order for a chase.
- **Text columns keep their letter case when grouped.** IRIS groups strings by an uppercase
  collation and would answer `GOLDEN OVEN BAKERY` to a `GROUP BY`, which is every query Tableau
  sends; the views mark their text columns `%EXACT`.

`tests/check_bi_views.py` checks every view against the raw CSV files and the app's APIs.

## The report

![Tableau dashboard: Ribbon & Box Packaging picked, with its late shipments, the 70 Christmas orders that wait on its deliveries, its chase row and the calls already raised in SCO](../docs/images/tableau.png)

[`twelve-days.twb`](twelve-days.twb) has one dashboard, *Whom to call*, on four live data sources:

| Sheet | Data source | What it shows |
|---|---|---|
| On time by supplier | `SupplierShipments` | On-time and late shipments per supplier, worst on-time share first: Prairie Crunch Snacks (159 of 267) and Golden Oven Bakery (186 of 292) |
| How late | `SupplierShipments` | Late shipments by days late |
| Christmas orders waiting | `OrderInbound` related to `PlanOrders` on SalesOrderId | Christmas orders per store that wait on the supplier's inbound, coloured by the plan's outcome |
| Inbound to chase | `ChaseList` | The inbound Christmas baskets wait for, with how late it can be and what is at risk |
| Calls raised in SCO | `Decisions` (open) | The pack-early and re-promise Issues the plan already raised in SCO |

Two filter actions make it a workflow. **Click a supplier**: the three sheets beside it show only that
supplier. Ribbon & Box Packaging, for example, is late 7 times, 70 Christmas orders wait on its
deliveries, and its inbound is on the chase list. **Click a store** in the orders chart: the SCO
calls show only that store's. Golden Oven Bakery, with the most late shipments (106), shows no waiting orders:
the orders its open shipments feed are not wanted by Christmas.

To build the same report yourself, put the views together as in the table, with the two actions on
Supplier (from `SupplierShipments` to the same field in `OrderInbound` and `ChaseList`) and
Customer (from `OrderInbound` to `Decisions`).

## IRIS over generic JDBC: what to know

- **Use dates as Exact Date.** For Year, Month or Day, Tableau's SQL-92 dialect writes
  `EXTRACT(...)`, which IRIS SQL does not have (it has `YEAR()`, `MONTH()`, `DATEPART()`). An exact
  date is sent as the column itself.
- **Two related views with the same column name.** Tableau groups by the select alias
  (`GROUP BY "Customer"`), and IRIS reads that as the column, which both views have (SQLCODE -27).
  The workbook's connection turns that off (`CAP_QUERY_GROUP_BY_ALIAS` = no). Build new sheets
  inside `twelve-days.twb` to keep that setting.
