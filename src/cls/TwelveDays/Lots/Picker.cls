/// Chooses which inventory lot to ship next: first expiring first out, skipping lots
/// that are empty, already expired, or too close to expiry to reach a store shelf.
///
/// The rule, at day level: a lot can ship only if it expires AFTER shipDate + minDays.
/// With the default 21 days and a Dec 11 ship date, a lot expiring on Jan 1 is too soon
/// and a lot expiring on Jan 2 can ship.
Class TwelveDays.Lots.Picker
{

/// Returns the decision for one item as a JSON string (see the REST API for the shape).
/// <var>quantity</var> is optional: when given, the answer also lists the lots to pick to fill it.
ClassMethod Next(item As %String, shipDate As %String = "2026-12-11", minDays As %Integer = 21, location As %String = "", quantity As %Integer = 0) As %String [ Language = python ]
{
    import iris, json
    from datetime import date, timedelta

    ship = date.fromisoformat(shipDate)
    cutoff = ship + timedelta(days=int(minDays))

    # The uid comparison ignores case (default SQLUPPER collation); answer with the stored id.
    product = list(iris.sql.exec("SELECT %EXACT(uid), name, type FROM SC_Data.Product WHERE uid = ?", item))
    if not product:
        return json.dumps({"item": item, "error": "unknown item"})
    item, name, ptype = product[0]

    sql = ("SELECT uid, lotNumber, siteLocationId, quantity, expirationDate "
           "FROM SC_Data.ProductInventory WHERE productId = ?")
    args = [item]
    if location:
        sql += " AND siteLocationId = ?"
        args.append(location)
    sql += " ORDER BY expirationDate, uid"

    shippable, skipped = [], []
    for uid, lot, loc, qty, expires in iris.sql.exec(sql, *args):
        qty = int(float(qty or 0))
        exp_day = date.fromisoformat(str(expires)[:10])
        entry = {"lotNumber": lot, "uid": uid, "location": loc, "quantity": qty,
                 "expires": str(expires)[:16], "daysLeft": (exp_day - ship).days}
        if qty <= 0:
            entry["reason"] = "empty"
        elif exp_day < ship:
            entry["reason"] = "expired"
        elif exp_day <= cutoff:
            entry["reason"] = f"expires within {minDays} days"
        else:
            shippable.append(entry)
            continue
        skipped.append(entry)

    result = {
        "item": item, "name": name, "type": ptype,
        "shipDate": ship.isoformat(), "minDays": int(minDays),
        "rule": f"ships only if it expires after {cutoff.isoformat()}",
        "lot": shippable[0] if shippable else None,
        "skipped": skipped,
        "shippableLots": len(shippable),
        "shippableQuantity": sum(e["quantity"] for e in shippable),
    }
    if not shippable:
        result["error"] = "no shippable lot" if skipped else "no stock"

    if quantity and int(quantity) > 0:
        need, pick = int(quantity), []
        for e in shippable:
            if need <= 0:
                break
            take = min(need, e["quantity"])
            pick.append({"lotNumber": e["lotNumber"], "uid": e["uid"], "take": take, "expires": e["expires"]})
            need -= take
        result["pick"] = {"requested": int(quantity), "picked": int(quantity) - need,
                          "short": need, "lots": pick}
    return json.dumps(result)
}

}
