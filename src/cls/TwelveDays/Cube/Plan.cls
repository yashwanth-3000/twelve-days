/// One fact per open sales order in the packing plan: whether it reaches the shelf by Christmas
/// Eve and what the plan suggests. Rebuilt after every plan.
Class TwelveDays.Cube.Plan Extends %DeepSee.CubeDefinition [ DependsOn = (TwelveDays.Data.PlanOrder, TwelveDays.Util.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="TwelveDaysPlan" displayName="Packing plan"
      sourceClass="TwelveDays.Data.PlanOrder" countMeasureName="%COUNT" defaultListing="Orders">
  <dimension name="outcome" displayName="Outcome" type="data">
    <hierarchy name="H1">
      <level name="outcome" displayName="Outcome" sourceProperty="outcome"/>
    </hierarchy>
  </dimension>
  <dimension name="christmas" displayName="Wanted by Christmas" type="data">
    <hierarchy name="H1">
      <level name="wanted" displayName="Wanted by Christmas"
             sourceExpression="$select(%source.wantedByChristmas:&quot;Yes&quot;,1:&quot;No&quot;)"/>
    </hierarchy>
  </dimension>
  <dimension name="promise" displayName="Promise" type="data">
    <hierarchy name="H1">
      <level name="promise" displayName="Promise"
             sourceExpression="$select(%source.repromise:&quot;Re-promise&quot;,1:&quot;Keep&quot;)"/>
    </hierarchy>
  </dimension>
  <dimension name="customer" displayName="Customer" type="data">
    <hierarchy name="H1">
      <level name="name" displayName="Customer"
             sourceExpression="##class(TwelveDays.Util.Lookup).CustomerName(%source.customerId)"/>
    </hierarchy>
  </dimension>
  <dimension name="shelfDay" displayName="On the shelf" sourceProperty="decidedOnShelf" type="time">
    <hierarchy name="H1">
      <level name="day" displayName="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <measure name="orderValue" displayName="Order value" sourceProperty="orderValue" aggregate="SUM" type="number" scale="2"/>
  <measure name="baskets" displayName="Baskets" sourceProperty="baskets" aggregate="SUM" type="integer"/>
  <listing name="Orders" fieldList="salesOrderId,customerId,baskets,requestShipDate,requestedDelivery,committedDelivery,packDay,onShelf,decidedPackDay,decidedOnShelf,outcome,repromise"/>
</cube>
}

}
