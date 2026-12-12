/// IRIS BI cube with one fact per product (SC.Data.Product). For the gift baskets (type Product) it
/// holds the revenue of store orders placed up to the as-of date and the demand plan for the next 28
/// days next to the units already booked to ship in those days. The issue KPI HRCTBasketsAbovePlan
/// raises one SCO issue per basket whose booked units exceed the plan. For the parts it holds the
/// store orders that cannot be packed because the part is short (<method>HRCT.Metrics.Packing</method>);
/// the issue KPI HRCTPartsBlocking raises one SCO issue per such part.
Class HRCT.Cube.BasketPlan Extends %DeepSee.CubeDefinition [ DependsOn = (HRCT.AsOf, HRCT.Metrics, HRCT.Actions) ]
{

/// Rebuild when the as-of date changes.
Parameter ASOFDEPENDENT = 1;

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="HRCTBasketPlan" displayName="Revenue and demand plan by basket (as-of date)"
  sourceClass="SC.Data.Product" countMeasureName="%COUNT">
  <dimension name="ProductType" displayName="Product type" type="data">
    <hierarchy name="H1">
      <level name="Type" displayName="Type" sourceProperty="type" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Product" displayName="Product" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Product" sourceProperty="name" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Category" displayName="Category" type="data">
    <hierarchy name="H1">
      <level name="Category" displayName="Category" sourceProperty="productCategory" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="PlanStatus" displayName="Plan status" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Plan status"
        sourceExpression="##class(HRCT.Metrics).PlanStatus(%source.uid)"/>
    </hierarchy>
  </dimension>
  <dimension name="PlanAction" displayName="Raise the plan" type="data">
    <hierarchy name="H1">
      <level name="State" displayName="State"
        sourceExpression="##class(HRCT.Actions).State(&quot;HRCTBasketsAbovePlan&quot;,%source.uid)"/>
    </hierarchy>
  </dimension>
  <dimension name="PackAction" displayName="Store orders wait for the part" type="data">
    <hierarchy name="H1">
      <level name="State" displayName="State"
        sourceExpression="##class(HRCT.Actions).State(&quot;HRCTPartsBlocking&quot;,%source.uid)"/>
    </hierarchy>
  </dimension>
  <measure name="BlockedOrders" displayName="Store orders that wait for the part"
    sourceExpression="##class(HRCT.Metrics).PartFact(%source.uid,&quot;orders&quot;)" aggregate="SUM" type="integer"/>
  <measure name="MissingUnits" displayName="Units missing for the store orders due"
    sourceExpression="##class(HRCT.Metrics).PartFact(%source.uid,&quot;missing&quot;)" aggregate="SUM" type="number"/>
  <measure name="Revenue" displayName="Revenue (USD)"
    sourceExpression="##class(HRCT.Metrics).BasketFact(%source.uid,&quot;revenue&quot;)" aggregate="SUM" type="number"/>
  <measure name="PlannedUnits" displayName="Planned units, next 28 days"
    sourceExpression="##class(HRCT.Metrics).BasketFact(%source.uid,&quot;planned&quot;)" aggregate="SUM" type="number"/>
  <measure name="BookedUnits" displayName="Booked units, next 28 days"
    sourceExpression="##class(HRCT.Metrics).BasketFact(%source.uid,&quot;booked&quot;)" aggregate="SUM" type="number"/>
  <measure name="PlannedValue" displayName="Planned revenue, next 28 days (USD)"
    sourceExpression="##class(HRCT.Metrics).BasketFact(%source.uid,&quot;plannedValue&quot;)" aggregate="SUM" type="number"/>
  <measure name="BookedValue" displayName="Booked revenue, next 28 days (USD)"
    sourceExpression="##class(HRCT.Metrics).BasketFact(%source.uid,&quot;bookedValue&quot;)" aggregate="SUM" type="number"/>
  <measure name="AtRisk" displayName="Booked above plan (USD)"
    sourceExpression="##class(HRCT.Metrics).BasketFact(%source.uid,&quot;atRisk&quot;)" aggregate="SUM" type="number"/>
  <listing name="Products" displayName="Products" fieldList="uid,name,productCategory"/>
</cube>
}

}
