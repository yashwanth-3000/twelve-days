# Twelve Days in Tableau

Twelve Days publishes its plan and SCO's own data as SQL views in the schema `TwelveDays_BI`.
They are made for a BI tool: one flat table per question, readable column names, real dates and
no internal codes. Tableau Desktop reads them live over JDBC with the driver that ships inside the
SCO image.

The report this is for: **Sam picks a supplier, sees its late shipments and the store orders that
wait for its inbound, and decides whom to call** (the supplier to chase, or the store to give a new
date).

## Connect Tableau Desktop

1. Start Twelve Days (`docker compose up -d`, see the main README). The superserver port 1972 is
   published by `docker-compose.yml`.
2. Copy the InterSystems JDBC driver out of the running container into Tableau's driver folder.

   macOS:
   ```bash
   mkdir -p ~/Library/Tableau/Drivers
   docker cp twelve-days-sco:/usr/irissys/dev/java/lib/1.8/intersystems-jdbc-3.10.5.jar ~/Library/Tableau/Drivers/
   ```
   Windows: copy the same file to `C:\Program Files\Tableau\Drivers`.

   Then start (or restart) Tableau Desktop.
3. **Connect > To a Server > Other Databases (JDBC)**, and fill in:

   | Field | Value |
   |---|---|
   | URL | `jdbc:IRIS://localhost:1972/SC` |
   | Dialect | SQL92 (Generic SQL-92) |
   | Username / Password | `SuperUser` / `SYS` (or your own SCO login) |

4. Pick the schema `TwelveDays_BI` and drag in the views below. A live connection follows every
   re-plan; an extract keeps a copy that opens without the server.

The driver registers `com.intersystems.jdbc.IRISDriver`, and Tableau finds it from the `jdbc:IRIS`
prefix of the URL. Tableau calls this connector "limited support": it is generic JDBC, not a named
InterSystems connector.

## The views

| View | One row per | Columns |
|---|---|---|
| `SupplierShipments` | supply shipment (1,777) | ShipmentId, SupplierId, Supplier, Status, RequestedDay, EstimatedDay, ArrivedDay, Outcome (`On time`, `Late`, `In transit`), DaysLate, Units, ShipmentValue |
| `OrderInbound` | open store order and an inbound it waits for (1,250) | SalesOrderId, CustomerId, Customer, WantedByChristmas, InboundKind (`Supply shipment`, `Purchase order`), InboundId, SupplierId, Supplier, Expected |
| `PlanOrders` | open store order (504) | SalesOrderId, CustomerId, Customer, Baskets, OrderValue, RequestedDelivery, CommittedDelivery, WantedByChristmas, Outcome, PackDay, OnShelf, DecidedPackDay, DecidedOnShelf, Repromise |
| `ChaseList` | inbound Christmas baskets wait for | InboundId, InboundKind, SupplierId, Supplier, Parts, Expected, NeededBy, Overdue, WorstSlipDays, OrdersAtRisk, ValueAtRisk |
| `Decisions` | plan decision (SCO Issue `PLAN-*`) | IssueId, Decision (`Pack early`, `Re-promise`, `Chase`), Description, Severity, Urgency, Status, Raised, Closed, Note |
| `Lots` | inventory lot (120) | LotUid, LotNumber, PartId, Part, Zone, Quantity, Value, Expires, LastShipDay |
| `ZoneHumidity` | warehouse zone and forecast hour | Zone, ZoneName, ForecastHour, Humidity, LotsAtRisk |
| `PackingDays` | packing day in the plan | PackDay, Baskets, ChristmasBaskets, Capacity |

Definitions are the app's own:

- **On time** means the shipment arrived on or before the requested day, compared by day, as in
  the `SupplierOnTimeDelivery` KPI.
- **ShipmentValue** is units times the part's cost, because the dataset leaves shipment line
  values empty.
- **LastShipDay** is 22 days before expiry: a lot ships on day D only if it expires after D + 21.

`tests/check_bi_views.py` checks every view against the raw CSV files and the app's APIs.

## Building the report

The four sheets, then one dashboard:

1. **On-time by supplier.** `SupplierShipments`, filter Outcome to `On time` and `Late`, Supplier on
   Rows, `COUNT` of ShipmentId split by Outcome as a stacked bar (or the on-time share as a
   calculated field). Golden Oven Bakery (186 of 292) and Prairie Crunch Snacks (159 of 267) stand out.
2. **Late shipments.** `SupplierShipments` filtered to `Late`: RequestedDay, ArrivedDay, DaysLate,
   Units, ShipmentValue, as a table or a DaysLate histogram.
3. **Store orders waiting on this supplier.** `OrderInbound`, filtered to WantedByChristmas = `Yes`.
   Show Customer, `COUNTD(SalesOrderId)` and the earliest Expected date, then join or blend
   `PlanOrders` on SalesOrderId to show whether each order still reaches the shelf.
4. **Whom to call.** `ChaseList` (inbound to chase, with WorstSlipDays and OrdersAtRisk) next to the
   open `Decisions` (re-promise calls to stores).

Put them on one dashboard. Use sheet 1 as a filter action on Supplier for sheets 2 and 3, and
Customer on sheet 3 as a filter on `Decisions`. Clicking a late supplier then shows its late
shipments, the Christmas orders that depend on its deliveries, and the calls already raised in SCO.
