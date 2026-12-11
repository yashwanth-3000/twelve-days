/// Compares what is in SCO with the CSV files it was loaded from, so a broken load
/// fails the build instead of producing quietly wrong numbers later.
Class TwelveDays.Setup.DataCheck
{

ClassMethod Run(dataset As %String) As %Status
{
    set problems = ..Check(dataset)
    if problems '= "" {
        return $$$ERROR($$$GeneralError, "Dataset check failed: "_problems)
    }
    write !, "Dataset check: every table matches its CSV file.", !
    return $$$OK
}

/// Returns "" when everything matches, otherwise a description of each mismatch.
ClassMethod Check(dataset As %String) As %String [ Language = python ]
{
    import csv, os, iris

    def csv_rows(name):
        with open(os.path.join(dataset, name), newline="", encoding="utf-8-sig") as f:
            return list(csv.DictReader(f))

    def scalar(sql, *args):
        for row in iris.sql.exec(sql, *args):
            return row[0]

    files = {
        "locations.csv": "Location", "carriers.csv": "Carrier", "suppliers.csv": "Supplier",
        "customers.csv": "Customer", "products.csv": "Product", "BOM.csv": "BOM",
        "inventoryThresholds.csv": "InventoryThreshold", "productInventory.csv": "ProductInventory",
        "demandPlan.csv": "DemandPlan", "purchaseOrders.csv": "PurchaseOrder",
        "purchaseOrderLines.csv": "PurchaseOrderLine", "supplyShipments.csv": "SupplyShipment",
        "supplyShipmentLines.csv": "SupplyShipmentLine", "salesOrders.csv": "SalesOrder",
        "salesOrderLines.csv": "SalesOrderLine", "salesShipments.csv": "SalesShipment",
        "salesShipmentLines.csv": "SalesShipmentLine",
    }
    problems = []
    for name, table in files.items():
        expected = len(csv_rows(name))
        actual = scalar(f"SELECT COUNT(*) FROM SC_Data.{table}")
        print(f"  {table:<20} {actual:>6} rows (CSV {expected})")
        if actual != expected:
            problems.append(f"{table} has {actual} rows, CSV has {expected}")

    # Columns the application depends on must be filled wherever the CSV has a value.
    required = [
        ("supplyShipments.csv", "DeliveryDate", "SupplyShipment", "actualTimeOfArrival"),
        ("supplyShipments.csv", "RequestedDeliveryDate", "SupplyShipment", "requestedTimeOfArrival"),
        ("supplyShipments.csv", "ETA", "SupplyShipment", "estimatedTimeOfArrival"),
        ("supplyShipments.csv", "TransportMode", "SupplyShipment", "transportMode"),
        ("salesShipments.csv", "DeliveryDate", "SalesShipment", "actualTimeOfArrival"),
        ("salesOrders.csv", "CommittedShipDate", "SalesOrder", "committedShipDate"),
        ("salesOrders.csv", "RequestedDeliveryDate", "SalesOrder", "requestedDeliveryDate"),
        ("productInventory.csv", "ExpirationDate", "ProductInventory", "expirationDate"),
        ("BOM.csv", "ItemId", "BOM", "itemId"),
    ]
    for name, header, table, column in required:
        expected = sum(1 for r in csv_rows(name) if r[header].strip())
        actual = scalar(f"SELECT COUNT({column}) FROM SC_Data.{table}")
        if actual != expected:
            problems.append(f"{table}.{column} filled {actual}, CSV {header} filled {expected}")

    # Spot-check that delivery dates landed in the right column, not just that they exist.
    delivered = {r["ID"]: r["DeliveryDate"][:16] for r in csv_rows("supplyShipments.csv") if r["DeliveryDate"]}
    wrong = 0
    for uid, ata in iris.sql.exec("SELECT uid, actualTimeOfArrival FROM SC_Data.SupplyShipment "
                                  "WHERE actualTimeOfArrival IS NOT NULL"):
        if str(ata)[:16] != delivered.get(uid):
            wrong += 1
    if wrong:
        problems.append(f"{wrong} supply shipments have a delivery time that differs from the CSV")

    # Inventory value, worked out from the CSVs: lot quantity times the part's purchase price.
    price = {}
    for r in csv_rows("purchaseOrderLines.csv"):
        price[r["ProductId"]] = float(r["Value"]) / float(r["Quantity"])
    expected = round(sum(float(r["Quantity"]) * price[r["ProductId"]] for r in csv_rows("productInventory.csv")), 2)
    actual = round(float(scalar("SELECT SUM(inventoryValue) FROM SC_Data.ProductInventory") or 0), 2)
    print(f"  inventory value      {actual:,.2f} USD (CSV {expected:,.2f})")
    if abs(actual - expected) > 0.05:
        problems.append(f"inventory value is {actual}, CSV gives {expected}")

    return "; ".join(problems)
}

}
