/// Where a sales order stands on the snapshot day. Shared by the sales order cube, its KPIs and
/// the REST API, so every screen counts the same orders.
///
/// An order is open when its status is Open or PartialShip and at least one line has not been
/// fully shipped yet. (16 orders still say Open or PartialShip although every line has shipped;
/// they are not counted as open.)
Class TwelveDays.Orders.Status
{

/// 1 if the order still has something to ship.
ClassMethod IsOpen(orderId As %String) As %Boolean
{
    if '$data(^||TwelveDays.OpenOrders) do ..LoadOpen()
    return $data(^||TwelveDays.OpenOrders(orderId))
}

/// %EXACT keeps the ids as stored: DISTINCT on a default (SQLUPPER) string column returns them upper-cased.
ClassMethod LoadOpen() [ Private ]
{
    set ^||TwelveDays.OpenOrders = 1
    set rs = ##class(%SQL.Statement).%ExecDirect(,
        "SELECT DISTINCT %EXACT(l.salesOrderId) FROM SC_Data.SalesOrderLine l "_
        "JOIN SC_Data.SalesOrder o ON o.uid = l.salesOrderId "_
        "WHERE o.orderStatus IN ('OPEN', 'PARTIALSHIP') "_
        "AND l.quantity > (SELECT COALESCE(SUM(s.quantityShipped), 0) FROM SC_Data.SalesShipmentLine s "_
        "WHERE s.salesOrderLineId = l.uid)")
    while rs.%Next() { set ^||TwelveDays.OpenOrders(rs.%GetData(1)) = "" }
}

/// "Open" or "Shipped".
ClassMethod OrderState(orderId As %String) As %String
{
    return $select(..IsOpen(orderId): "Open", 1: "Shipped")
}

/// For open orders: "PastDue" (committed ship day before the snapshot day), "DueToday" or "DueLater".
/// "Shipped" for orders with nothing left to ship.
ClassMethod DueState(orderId As %String, committedShip As %String) As %String
{
    if '..IsOpen(orderId) return "Shipped"
    set day = $piece(committedShip, " "), asof = ##class(TwelveDays.Util.Dates).#ASOF
    return $select(day = "": "DueLater", day ] asof: "DueLater", day = asof: "DueToday", 1: "PastDue")
}

/// For open orders the customer wants by Christmas (requested delivery on or before 24 December):
/// "LateForChristmas" when the committed delivery is 25 December or later, else "InTimeForChristmas".
/// "AfterChristmas" when the customer asked for a later date, "Shipped" when nothing is left to ship.
ClassMethod Christmas(orderId As %String, requested As %String, committed As %String) As %String
{
    if '..IsOpen(orderId) return "Shipped"
    set eve = ##class(TwelveDays.Util.Dates).#CHRISTMASEVE
    if $piece(requested, " ") ] eve return "AfterChristmas"
    return $select($piece(committed, " ") ] eve: "LateForChristmas", 1: "InTimeForChristmas")
}

}
