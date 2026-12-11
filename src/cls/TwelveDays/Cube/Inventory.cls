/// One fact per inventory lot: its value and units, and whether it is expired, expires within
/// the 21-day shipping window, or can still ship (measured from the snapshot day).
Class TwelveDays.Cube.Inventory Extends %DeepSee.CubeDefinition [ DependsOn = (TwelveDays.Util.Dates, TwelveDays.Util.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="TwelveDaysInventory" displayName="Inventory by expiry"
      sourceClass="SC.Data.ProductInventory" countMeasureName="%COUNT" defaultListing="Lots">
  <dimension name="product" displayName="Part" type="data">
    <hierarchy name="H1">
      <level name="name" displayName="Part"
             sourceExpression="##class(TwelveDays.Util.Lookup).ProductName(%source.productId)"/>
    </hierarchy>
  </dimension>
  <dimension name="expiryState" displayName="Expiry" type="data">
    <hierarchy name="H1">
      <level name="state" displayName="Expiry state"
             sourceExpression="##class(TwelveDays.Util.Dates).ExpiryState(%source.expirationDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="expiryRisk" displayName="Can ship" type="data">
    <hierarchy name="H1">
      <level name="risk" displayName="Risk"
             sourceExpression="##class(TwelveDays.Util.Dates).ExpiryRisk(%source.expirationDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="expiryDay" displayName="Expires" sourceProperty="expirationDate" type="time">
    <hierarchy name="H1">
      <level name="month" displayName="Month" timeFunction="MonthYear"/>
      <level name="week" displayName="Week" timeFunction="WeekYear"/>
    </hierarchy>
  </dimension>
  <measure name="value" displayName="Value (USD)" sourceProperty="inventoryValue" aggregate="SUM" type="number" scale="2"/>
  <measure name="units" displayName="Units" sourceProperty="quantity" aggregate="SUM" type="number" scale="0"/>
  <listing name="Lots" fieldList="lotNumber,productId,quantity,expirationDate,inventoryValue"/>
</cube>
}

}
