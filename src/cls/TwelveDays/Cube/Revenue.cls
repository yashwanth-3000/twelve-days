/// One fact per sales order line: the basket sold and its price. Each line is one basket.
Class TwelveDays.Cube.Revenue Extends %DeepSee.CubeDefinition [ DependsOn = TwelveDays.Util.Lookup ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="TwelveDaysRevenue" displayName="Revenue by basket"
      sourceClass="SC.Data.SalesOrderLine" countMeasureName="%COUNT" defaultListing="Lines">
  <dimension name="product" displayName="Basket" type="data">
    <hierarchy name="H1">
      <level name="name" displayName="Basket"
             sourceExpression="##class(TwelveDays.Util.Lookup).ProductName(%source.productId)"/>
    </hierarchy>
  </dimension>
  <dimension name="placedDay" displayName="Placed" type="time"
             sourceExpression="##class(TwelveDays.Util.Lookup).OrderPlaced(%source.salesOrderId)">
    <hierarchy name="H1">
      <level name="week" displayName="Week" timeFunction="WeekYear"/>
      <level name="day" displayName="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <measure name="revenue" displayName="Revenue (USD)" sourceProperty="value" aggregate="SUM" type="number" scale="2"/>
  <measure name="baskets" displayName="Baskets" sourceProperty="quantity" aggregate="SUM" type="number" scale="0"/>
  <listing name="Lines" fieldList="salesOrderId,lineNumber,productId,quantity,value"/>
</cube>
}

}
