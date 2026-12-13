/// IRIS BI cube with one fact per supplier (SC.Data.Supplier): deliveries up to the as-of date, how
/// many arrived more than 8 hours after the requested time and after the promised time, the purchase
/// orders due in the next 7 days, the store orders that wait for a part on one of its overdue
/// shipments, and whether the supplier gets a call today (the rule: <method>HRCT.Metrics.Suppliers</method>). The issue KPI HRCTSuppliersToCall raises one
/// SCO issue per supplier whose CallAction state is Open. Rebuilt when the as-of date changes;
/// <class>HRCT.Actions</class> updates one fact when its line is closed.
Class HRCT.Cube.SupplierRisk Extends %DeepSee.CubeDefinition [ DependsOn = (HRCT.AsOf, HRCT.Metrics, HRCT.Actions) ]
{

/// Rebuild when the as-of date changes.
Parameter ASOFDEPENDENT = 1;

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="HRCTSupplierRisk" displayName="Supplier risk (as-of date)"
  sourceClass="SC.Data.Supplier" countMeasureName="%COUNT">
  <dimension name="Supplier" displayName="Supplier" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Supplier" sourceProperty="name" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="LateShare" displayName="Late deliveries" type="data">
    <hierarchy name="H1">
      <level name="Band" displayName="Share late"
        sourceExpression="##class(HRCT.Metrics).SupplierFact(%source.uid,&quot;band&quot;)" nullReplacement="No deliveries"/>
    </hierarchy>
  </dimension>
  <dimension name="CallAction" displayName="Call today" type="data">
    <hierarchy name="H1">
      <level name="State" displayName="State"
        sourceExpression="##class(HRCT.Actions).State(&quot;HRCTSuppliersToCall&quot;,%source.uid)"/>
    </hierarchy>
  </dimension>
  <measure name="Delivered" displayName="Deliveries"
    sourceExpression="##class(HRCT.Metrics).SupplierFact(%source.uid,&quot;delivered&quot;)" aggregate="SUM" type="integer"/>
  <measure name="Late" displayName="Late deliveries"
    sourceExpression="##class(HRCT.Metrics).SupplierFact(%source.uid,&quot;late&quot;)" aggregate="SUM" type="integer"/>
  <measure name="LatePromised" displayName="Deliveries after the promised time"
    sourceExpression="##class(HRCT.Metrics).SupplierFact(%source.uid,&quot;latePromised&quot;)" aggregate="SUM" type="integer"/>
  <measure name="BlockedOrders" displayName="Store orders waiting for its overdue shipment"
    sourceExpression="##class(HRCT.Metrics).SupplierFact(%source.uid,&quot;blockedOrders&quot;)" aggregate="SUM" type="integer"/>
  <measure name="DueOrders" displayName="Purchase orders due in 7 days"
    sourceExpression="##class(HRCT.Metrics).SupplierFact(%source.uid,&quot;dueOrders&quot;)" aggregate="SUM" type="integer"/>
  <measure name="DueValue" displayName="Value due in 7 days (USD)"
    sourceExpression="##class(HRCT.Metrics).SupplierFact(%source.uid,&quot;dueValue&quot;)" aggregate="SUM" type="number"/>
  <measure name="DueUnits" displayName="Units due in 7 days"
    sourceExpression="##class(HRCT.Metrics).SupplierFact(%source.uid,&quot;dueUnits&quot;)" aggregate="SUM" type="number"/>
  <listing name="Suppliers" displayName="Suppliers" fieldList="uid,name"/>
</cube>
}

}
