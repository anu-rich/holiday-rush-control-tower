/// IRIS BI cube with one fact per location (SC.Data.Location). The warehouse carries what Sam has to
/// act on in the building: stock that has expired or is too close to expiry to ship, and store orders
/// past their committed delivery date. The issue KPIs HRCTStockToClear and HRCTOrdersToChase raise one
/// SCO issue each for a location whose StockAction or OrdersAction state is Open.
Class HRCT.Cube.SiteRisk Extends %DeepSee.CubeDefinition [ DependsOn = (HRCT.AsOf, HRCT.Metrics, HRCT.Actions) ]
{

/// Rebuild when the as-of date changes.
Parameter ASOFDEPENDENT = 1;

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="HRCTSiteRisk" displayName="Distribution center actions (as-of date)"
  sourceClass="SC.Data.Location" countMeasureName="%COUNT">
  <dimension name="Location" displayName="Location" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Location" sourceProperty="name" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="LocationType" displayName="Location type" type="data">
    <hierarchy name="H1">
      <level name="Type" displayName="Type" sourceProperty="type" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="StockAction" displayName="Stock to clear" type="data">
    <hierarchy name="H1">
      <level name="State" displayName="State"
        sourceExpression="##class(HRCT.Actions).State(&quot;HRCTStockToClear&quot;,%source.uid)"/>
    </hierarchy>
  </dimension>
  <dimension name="OrdersAction" displayName="Store orders to chase" type="data">
    <hierarchy name="H1">
      <level name="State" displayName="State"
        sourceExpression="##class(HRCT.Actions).State(&quot;HRCTOrdersToChase&quot;,%source.uid)"/>
    </hierarchy>
  </dimension>
  <measure name="ExpiredUnits" displayName="Expired units"
    sourceExpression="##class(HRCT.Metrics).SiteFact(%source.uid,&quot;expiredUnits&quot;)" aggregate="SUM" type="number"/>
  <measure name="WindowUnits" displayName="Units too close to expiry"
    sourceExpression="##class(HRCT.Metrics).SiteFact(%source.uid,&quot;windowUnits&quot;)" aggregate="SUM" type="number"/>
  <measure name="ShipFirstUnits" displayName="Units leaving the window within 7 days"
    sourceExpression="##class(HRCT.Metrics).SiteFact(%source.uid,&quot;shipFirstUnits&quot;)" aggregate="SUM" type="number"/>
  <measure name="ClearValue" displayName="Value of stock to clear (USD)"
    sourceExpression="##class(HRCT.Metrics).SiteFact(%source.uid,&quot;clearValue&quot;)" aggregate="SUM" type="number"/>
  <measure name="LateOrders" displayName="Store orders past committed date"
    sourceExpression="##class(HRCT.Metrics).SiteFact(%source.uid,&quot;lateOrders&quot;)" aggregate="SUM" type="integer"/>
  <measure name="LateValue" displayName="Value of late store orders (USD)"
    sourceExpression="##class(HRCT.Metrics).SiteFact(%source.uid,&quot;lateValue&quot;)" aggregate="SUM" type="number"/>
  <listing name="Locations" displayName="Locations" fieldList="uid,name,city,stateProvince"/>
</cube>
}

}
