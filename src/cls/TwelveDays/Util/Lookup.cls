/// Small cached lookups used while cubes are built.
Class TwelveDays.Util.Lookup
{

ClassMethod SupplierName(id As %String) As %String
{
    if id = "" return ""
    if $data(^||TwelveDays.Supplier(id), name) return name
    &sql(SELECT name INTO :name FROM SC_Data.Supplier WHERE uid = :id)
    set name = $select(SQLCODE = 0: name, 1: id)
    set ^||TwelveDays.Supplier(id) = name
    return name
}

}
