/// One fact per sales order: its value, customer, and where it stands on the snapshot day
/// (open or shipped, past due, late for Christmas). See TwelveDays.Orders.Status for the rules.
Class TwelveDays.Cube.SalesOrders Extends %DeepSee.CubeDefinition [ DependsOn = (TwelveDays.Orders.Status, TwelveDays.Util.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="TwelveDaysSalesOrders" displayName="Sales orders"
      sourceClass="SC.Data.SalesOrder" countMeasureName="%COUNT" defaultListing="Orders">
  <dimension name="customer" displayName="Customer" type="data">
    <hierarchy name="H1">
      <level name="name" displayName="Customer"
             sourceExpression="##class(TwelveDays.Util.Lookup).CustomerName(%source.customerId)"/>
    </hierarchy>
  </dimension>
  <dimension name="orderState" displayName="Open or shipped" type="data">
    <hierarchy name="H1">
      <level name="state" displayName="State"
             sourceExpression="##class(TwelveDays.Orders.Status).OrderState(%source.uid)"/>
    </hierarchy>
  </dimension>
  <dimension name="dueState" displayName="Due" type="data">
    <hierarchy name="H1">
      <level name="state" displayName="Due state"
             sourceExpression="##class(TwelveDays.Orders.Status).DueState(%source.uid,%source.committedShipDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="christmas" displayName="Christmas" type="data">
    <hierarchy name="H1">
      <level name="state" displayName="Christmas"
             sourceExpression="##class(TwelveDays.Orders.Status).Christmas(%source.uid,%source.requestedDeliveryDate,%source.committedDeliveryDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="placedDay" displayName="Placed" sourceProperty="orderPlacedDate" type="time">
    <hierarchy name="H1">
      <level name="week" displayName="Week" timeFunction="WeekYear"/>
      <level name="day" displayName="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <measure name="orderValue" displayName="Order value (USD)" sourceProperty="orderValue" aggregate="SUM" type="number" scale="2"/>
  <listing name="Orders" fieldList="uid,customerId,orderStatus,orderValue,committedShipDate,requestedDeliveryDate,committedDeliveryDate"/>
</cube>
}

}
