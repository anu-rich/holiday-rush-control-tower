/// IRIS BI cube over the SCO inventory lots that have stock (SC.Data.ProductInventory with quantity
/// above 0, one fact per lot), with an expiry status computed against the as-of date (see
/// <class>HRCT.AsOf</class>) and the lot's purchase value. Because the status is computed when facts
/// are built, <method>HRCT.AsOf.Refresh</method> rebuilds this cube whenever the effective as-of date
/// changes. The listing makes the cube usable by SCO issue KPIs, which need one.
Class HRCT.Cube.LotExpiry Extends %DeepSee.CubeDefinition [ DependsOn = (HRCT.AsOf, HRCT.Metrics) ]
{

/// Rebuild when the as-of date changes.
Parameter ASOFDEPENDENT = 1;

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="HRCTLotExpiry" displayName="Lot expiry (as-of date)"
  sourceClass="SC.Data.ProductInventory" countMeasureName="%COUNT"
  buildRestriction="quantity > 0">
  <dimension name="ExpiryStatus" displayName="Expiry status" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Status"
        sourceExpression="##class(HRCT.AsOf).ExpiryStatus(%source.expirationDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="DaysLeft" displayName="Days left" type="data">
    <hierarchy name="H1">
      <level name="Range" displayName="Days left"
        sourceExpression="##class(HRCT.AsOf).DaysLeft(%source.expirationDate)"
        rangeExpression="(,0]:expired;[1,21]:1 to 21 days;[22,28]:22 to 28 days;[29,):29 days or more;"
        nullReplacement="no date"/>
    </hierarchy>
  </dimension>
  <dimension name="Product" displayName="Product" type="data">
    <hierarchy name="H1">
      <level name="ProductId" displayName="Product" sourceProperty="productId"/>
    </hierarchy>
  </dimension>
  <dimension name="ProductName" displayName="Product name" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Product name"
        sourceExpression="##class(HRCT.Metrics).Lookup(&quot;productName&quot;,%source.productId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Category" displayName="Category" type="data">
    <hierarchy name="H1">
      <level name="Category" displayName="Category"
        sourceExpression="##class(HRCT.Metrics).Lookup(&quot;category&quot;,%source.productId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Site" displayName="Site" type="data">
    <hierarchy name="H1">
      <level name="LocationId" displayName="Site" sourceProperty="siteLocationId"/>
    </hierarchy>
  </dimension>
  <measure name="Quantity" displayName="Quantity" sourceProperty="quantity" aggregate="SUM" type="number"/>
  <measure name="Value" displayName="Purchase value (USD)"
    sourceExpression="##class(HRCT.Metrics).LotValue(%source.productId,%source.quantity)" aggregate="SUM" type="number"/>
  <listing name="Lots" displayName="Lots" fieldList="uid,productId,siteLocationId,quantity,expirationDate"/>
</cube>
}

}
