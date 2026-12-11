/// One fact per supply shipment: who sent it, when it was asked for, and whether it came on time.
Class TwelveDays.Cube.SupplierDelivery Extends %DeepSee.CubeDefinition [ DependsOn = (SC.Data.SupplyShipment, TwelveDays.Util.Dates, TwelveDays.Util.Lookup) ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="TwelveDaysSupplierDelivery" displayName="Supplier delivery"
      sourceClass="SC.Data.SupplyShipment" countMeasureName="%COUNT" defaultListing="Shipments">
  <dimension name="supplier" displayName="Supplier" type="data">
    <hierarchy name="H1">
      <level name="name" displayName="Supplier"
             sourceExpression="##class(TwelveDays.Util.Lookup).SupplierName(%source.supplierId)"/>
    </hierarchy>
  </dimension>
  <dimension name="deliveryOutcome" displayName="Delivery outcome" type="data">
    <hierarchy name="H1">
      <level name="outcome" displayName="Outcome"
             sourceExpression="##class(TwelveDays.Util.Dates).Outcome(%source.actualTimeOfArrival,%source.requestedTimeOfArrival)"/>
    </hierarchy>
  </dimension>
  <dimension name="shipmentState" displayName="Shipment state" type="data">
    <hierarchy name="H1">
      <level name="state" displayName="State"
             sourceExpression="$select(%source.actualTimeOfArrival'=&quot;&quot;:&quot;Delivered&quot;,1:&quot;InTransit&quot;)"/>
    </hierarchy>
  </dimension>
  <dimension name="requestedDay" displayName="Requested delivery" sourceProperty="requestedTimeOfArrival" type="time">
    <hierarchy name="H1">
      <level name="week" displayName="Week" timeFunction="WeekYear"/>
      <level name="day" displayName="Day" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <measure name="onTimeRate" displayName="On-time rate (%)" aggregate="AVG" type="number" scale="1"
           sourceExpression="$case(##class(TwelveDays.Util.Dates).Outcome(%source.actualTimeOfArrival,%source.requestedTimeOfArrival),&quot;OnTime&quot;:100,&quot;Late&quot;:0,:&quot;&quot;)"/>
  <measure name="daysLate" displayName="Days late (avg)" aggregate="AVG" type="number" scale="1"
           sourceExpression="##class(TwelveDays.Util.Dates).DaysLate(%source.actualTimeOfArrival,%source.requestedTimeOfArrival)"/>
  <listing name="Shipments" fieldList="uid,supplierId,requestedTimeOfArrival,actualTimeOfArrival,estimatedTimeOfArrival,status"/>
</cube>
}

}
