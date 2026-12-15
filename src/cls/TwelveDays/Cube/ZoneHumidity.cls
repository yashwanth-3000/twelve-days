/// One fact per warehouse zone and forecast hour: expected humidity and how many stored lots
/// it puts above their limit. Rebuilt after every weather refresh.
Class TwelveDays.Cube.ZoneHumidity Extends %DeepSee.CubeDefinition [ DependsOn = TwelveDays.Data.ZoneHumidity ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="TwelveDaysZoneHumidity" displayName="Warehouse zone humidity"
      sourceClass="TwelveDays.Data.ZoneHumidity" countMeasureName="%COUNT" defaultListing="Hours">
  <dimension name="zone" displayName="Zone" type="data">
    <hierarchy name="H1">
      <level name="zone" displayName="Zone" sourceProperty="zone"/>
    </hierarchy>
  </dimension>
  <dimension name="riskState" displayName="Risk" type="data">
    <hierarchy name="H1">
      <level name="state" displayName="State"
             sourceExpression="$select(%source.lotsAtRisk&gt;0:&quot;LotsAtRisk&quot;,1:&quot;Safe&quot;)"/>
    </hierarchy>
  </dimension>
  <dimension name="forecastDay" displayName="Forecast day" sourceProperty="forecastHour" type="time">
    <hierarchy name="H1">
      <level name="day" displayName="Day" timeFunction="DayMonthYear" timeFormat="dd mmm"/>
      <level name="hour" displayName="Hour" timeFunction="HourNumber"/>
    </hierarchy>
  </dimension>
  <measure name="peakHumidity" displayName="Peak humidity (%)" sourceProperty="humidity" aggregate="MAX" type="integer"/>
  <measure name="averageHumidity" displayName="Average humidity (%)" sourceProperty="humidity" aggregate="AVG" type="number" scale="0"/>
  <measure name="hoursAtRisk" displayName="Hours at risk" aggregate="SUM" type="integer"
           sourceExpression="$select(%source.lotsAtRisk&gt;0:1,1:0)"/>
  <measure name="lotsAtRisk" displayName="Lots above limit, worst hour" sourceProperty="lotsAtRisk" aggregate="MAX" type="integer"/>
  <listing name="Hours" fieldList="zone,forecastHour,humidity,lotsAtRisk"/>
</cube>
}

}
