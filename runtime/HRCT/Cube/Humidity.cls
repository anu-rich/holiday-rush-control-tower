/// IRIS BI cube over SCO's custom object HumidityReading (one fact per stored hour). Compiled when the
/// container starts, after <class>HRCT.Weather.Setup</class> has created the custom object through
/// SCO's Data Model API, and rebuilt after every forecast (<class>HRCT.Weather.Forecast</class>).
/// The Window dimension marks the 72 hours that follow the forecast's first hour.
Class HRCT.Cube.Humidity Extends %DeepSee.CubeDefinition [ DependsOn = HRCT.Weather.Forecast ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="HRCTHumidity" displayName="Humidity at the distribution center"
  sourceClass="SC.Data.HumidityReading" countMeasureName="%COUNT">
  <dimension name="Window" displayName="Forecast window" type="data">
    <hierarchy name="H1">
      <level name="Window" displayName="Window"
        sourceExpression="##class(HRCT.Weather.Forecast).WindowOf(%source.source,%source.observedAt)"/>
    </hierarchy>
  </dimension>
  <dimension name="Band" displayName="Humidity band" type="data">
    <hierarchy name="H1">
      <level name="Band" displayName="Band"
        sourceExpression="##class(HRCT.Weather.Forecast).Band(%source.relativeHumidity)"/>
    </hierarchy>
  </dimension>
  <dimension name="Hour" displayName="Hour (US Eastern)" type="data">
    <hierarchy name="H1">
      <level name="Hour" displayName="Hour"
        sourceExpression="##class(HRCT.Weather.Forecast).HourLabel(%source.observedAt)"/>
    </hierarchy>
  </dimension>
  <dimension name="Source" displayName="Source" type="data">
    <hierarchy name="H1">
      <level name="Source" displayName="Source" sourceProperty="source" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Site" displayName="Site" type="data">
    <hierarchy name="H1">
      <level name="LocationId" displayName="Site" sourceProperty="locationId" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <measure name="RelativeHumidity" displayName="Relative humidity (percent)" sourceProperty="relativeHumidity" aggregate="AVG" type="number"/>
  <measure name="MaxRelativeHumidity" displayName="Highest relative humidity (percent)" sourceProperty="relativeHumidity" aggregate="MAX" type="number"/>
  <measure name="TemperatureC" displayName="Temperature (C)" sourceProperty="temperatureC" aggregate="AVG" type="number"/>
  <listing name="Readings" displayName="Readings" fieldList="uid,locationId,observedAt,relativeHumidity,temperatureC,source"/>
</cube>
}

}
