/// Fills in the parts of the contest dataset that SCO's built-in loader skips:
/// the bill of materials, transport mode and last position of shipments,
/// warehouse coordinates as numbers, a readable lot number for every inventory lot, and the
/// cost and value fields that the dataset leaves empty.
Class TwelveDays.Setup.DataFixes
{

ClassMethod Apply(dataset As %String) As %Status
{
    try {
        do ..LoadBOM(dataset)
        do ..ShipmentExtras(dataset)
        do ..LocationCoordinates()
        do ..LotNumbers()
        do ..Costs()
        set sc = $$$OK
    } catch ex {
        set sc = ex.AsStatus()
    }
    return sc
}

/// BOM.csv uses different headers from the SC_Data.BOM columns, so SCO's loader skips it.
ClassMethod LoadBOM(dataset As %String) [ Language = python ]
{
    import csv, os, iris

    # Start clean so a re-run never duplicates rows (DELETE on an empty table raises SQLCODE 100).
    if next(iter(iris.sql.exec("SELECT COUNT(*) FROM SC_Data.BOM")))[0]:
        iris.sql.exec("DELETE FROM SC_Data.BOM")
    # Columns are listed per row: passing Python None as a bound parameter does not become
    # SQL NULL in iris.sql.exec, so blank CSV fields are left out of the INSERT instead.
    with open(os.path.join(dataset, "BOM.csv"), newline="", encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            values = {
                "uid": row["bomid"], "productId": row["ProductId"], "itemId": row["ItemId"],
                "parentItemId": row["Parent Item Id"], "quantity": float(row["Quantity"]),
                "unitOfMeasure": row["Unit of Measure"],
                "isAlternate": 1 if row["Is Alternate"].strip().upper() == "YES" else 0,
                "substituteFor": row["SubstituteFor"],
            }
            values = {k: v for k, v in values.items() if v != ""}
            sql = (f"INSERT INTO SC_Data.BOM ({', '.join(values)}) "
                   f"VALUES ({', '.join('?' * len(values))})")
            try:
                iris.sql.exec(sql, *values.values())
            except Exception as e:
                raise RuntimeError(f"BOM row {row['bomid']} rejected: {e}") from e
}

/// TransportMode and LatestCoordinate are present in the CSVs but dropped by the loader.
ClassMethod ShipmentExtras(dataset As %String) [ Language = python ]
{
    import csv, os, iris

    for file, table in (("supplyShipments.csv", "SC_Data.SupplyShipment"),
                        ("salesShipments.csv", "SC_Data.SalesShipment")):
        with open(os.path.join(dataset, file), newline="", encoding="utf-8-sig") as f:
            for row in csv.DictReader(f):
                for header, column in (("TransportMode", "transportMode"),
                                       ("LatestCoordinate", "latestCoordinate")):
                    if row[header]:
                        iris.sql.exec(f"UPDATE {table} SET {column} = ? WHERE uid = ?",
                                      row[header], row["ID"])
}

/// Locations carry coordinates as one "lat, lon" string; store the numbers too.
ClassMethod LocationCoordinates() [ Language = python ]
{
    import iris

    rows = list(iris.sql.exec("SELECT uid, coordinates FROM SC_Data.Location"))
    for uid, coords in rows:
        if coords and "," in coords:
            lat, lon = (float(x) for x in coords.split(",", 1))
            iris.sql.exec("UPDATE SC_Data.Location SET latitude = ?, longitude = ? WHERE uid = ?",
                          lat, lon, uid)
}

/// The dataset identifies lots only by a UUID. Give each one a number a person can read
/// out on the warehouse floor: part, expiry date, and a sequence within that day.
ClassMethod LotNumbers() [ Language = python ]
{
    import iris

    rows = list(iris.sql.exec(
        "SELECT uid, productId, expirationDate FROM SC_Data.ProductInventory "
        "ORDER BY productId, expirationDate, uid"))
    seen = {}
    for uid, product, expires in rows:
        day = str(expires)[:10].replace("-", "")
        key = (product, day)
        seen[key] = seen.get(key, 0) + 1
        lot = f"{product}-{day}-{seen[key]:02d}"
        iris.sql.exec("UPDATE SC_Data.ProductInventory SET lotNumber = ? WHERE uid = ?", lot, uid)
}

/// products.csv has no cost column, but every purchase order line for a part has the same unit
/// price, so that is the part's cost. A basket's cost is the cost of its bill of materials.
/// Inventory value is quantity times part cost.
ClassMethod Costs() [ Language = python ]
{
    import iris

    prices = {}
    for product, value, qty in iris.sql.exec("SELECT productId, value, quantity FROM SC_Data.PurchaseOrderLine"):
        if qty and float(qty) > 0:
            prices.setdefault(product, set()).add(round(float(value) / float(qty), 4))
    cost = {}
    for product, seen in prices.items():
        if len(seen) != 1:
            raise RuntimeError(f"{product} is bought at {len(seen)} different unit prices; expected one")
        cost[product] = seen.pop()

    for basket, item, qty in iris.sql.exec("SELECT productId, itemId, quantity FROM SC_Data.BOM"):
        if basket not in prices:
            cost[basket] = cost.get(basket, 0) + cost[item] * float(qty)

    for product, value in cost.items():
        iris.sql.exec("UPDATE SC_Data.Product SET standardCost = ?, costCurrency = 'USD' WHERE uid = ?",
                      round(value, 2), product)
    for uid, product, qty in iris.sql.exec("SELECT uid, productId, quantity FROM SC_Data.ProductInventory"):
        iris.sql.exec("UPDATE SC_Data.ProductInventory SET inventoryValue = ?, valueCurrency = 'USD' WHERE uid = ?",
                      round(float(qty) * cost[product], 2), uid)
}

}
