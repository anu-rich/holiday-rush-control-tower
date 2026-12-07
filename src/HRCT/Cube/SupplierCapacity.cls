/// IRIS BI cube over this application's own dataset: the spare weekly capacity that the suppliers
/// confirmed for the holiday rush, one fact per record of SCO's ProductionCapacity object (the
/// facility is the supplier's site). With each offer it carries the supplier's late share on the
/// as-of date, so a backup can be judged in one query. Rebuilt when the as-of date changes.
Class HRCT.Cube.SupplierCapacity Extends %DeepSee.CubeDefinition [ DependsOn = (HRCT.AsOf, HRCT.Metrics) ]
{

/// Rebuild when the as-of date changes (the supplier's late share depends on it).
Parameter ASOFDEPENDENT = 1;

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="HRCTSupplierCapacity" displayName="Spare supplier capacity (own dataset)"
  sourceClass="SC.Data.ProductionCapacity" countMeasureName="%COUNT" defaultListing="Offers">
  <dimension name="Supplier" displayName="Supplier" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Supplier"
        sourceExpression="##class(HRCT.Metrics).SiteSupplierName(%source.facilityId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Product" displayName="Part" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Part"
        sourceExpression="##class(HRCT.Metrics).Lookup(&quot;productName&quot;,%source.productId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="LateShare" displayName="Supplier's late deliveries" type="data">
    <hierarchy name="H1">
      <level name="Band" displayName="Share late"
        sourceExpression="##class(HRCT.Metrics).SiteSupplierFact(%source.facilityId,&quot;band&quot;)" nullReplacement="No deliveries"/>
    </hierarchy>
  </dimension>
  <measure name="SpareUnits" displayName="Spare units per week" sourceProperty="bandwidth" aggregate="SUM" type="number"/>
  <measure name="LeadTimeDays" displayName="Lead time (days)" sourceProperty="leadTime" aggregate="MAX" type="number"/>
  <measure name="UnitCost" displayName="Price per unit (USD)" sourceProperty="unitCost" aggregate="AVG" type="number"/>
  <measure name="SupplierLatePct" displayName="Supplier's late share (percent)"
    sourceExpression="##class(HRCT.Metrics).SiteSupplierFact(%source.facilityId,&quot;latePct&quot;)" aggregate="MAX" type="number"/>
  <listing name="Offers" displayName="Capacity offers" fieldList="uid,facilityId,productId,bandwidth,leadTime,unitCost,status"/>
</cube>
}

}
