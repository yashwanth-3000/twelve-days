/// Small cached lookups used while cubes are built. The caches live for the process, so
/// Clear() is called before every build.
Class TwelveDays.Util.Lookup
{

/// Forgets every cached name and order state, so a rebuild sees the current data.
ClassMethod Clear()
{
    kill ^||TwelveDays.Supplier, ^||TwelveDays.Customer, ^||TwelveDays.Product, ^||TwelveDays.OrderPlaced
    kill ^||TwelveDays.OpenOrders
}

ClassMethod SupplierName(id As %String) As %String
{
    if id = "" return ""
    if $data(^||TwelveDays.Supplier(id), name) return name
    &sql(SELECT name INTO :name FROM SC_Data.Supplier WHERE uid = :id)
    set name = $select(SQLCODE = 0: name, 1: id)
    set ^||TwelveDays.Supplier(id) = name
    return name
}

ClassMethod CustomerName(id As %String) As %String
{
    if id = "" return ""
    if $data(^||TwelveDays.Customer(id), name) return name
    &sql(SELECT name INTO :name FROM SC_Data.Customer WHERE uid = :id)
    set name = $select(SQLCODE = 0: name, 1: id)
    set ^||TwelveDays.Customer(id) = name
    return name
}

ClassMethod ProductName(id As %String) As %String
{
    if id = "" return ""
    if $data(^||TwelveDays.Product(id), name) return name
    &sql(SELECT name INTO :name FROM SC_Data.Product WHERE uid = :id)
    set name = $select(SQLCODE = 0: name, 1: id)
    set ^||TwelveDays.Product(id) = name
    return name
}

/// The day a sales order was placed, for the lines of that order.
ClassMethod OrderPlaced(orderId As %String) As %String
{
    if orderId = "" return ""
    if $data(^||TwelveDays.OrderPlaced(orderId), placed) return placed
    &sql(SELECT orderPlacedDate INTO :placed FROM SC_Data.SalesOrder WHERE uid = :orderId)
    set placed = $select(SQLCODE = 0: placed, 1: "")
    set ^||TwelveDays.OrderPlaced(orderId) = placed
    return placed
}

}
