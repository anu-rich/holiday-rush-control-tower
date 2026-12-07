/// IRIS BI cube with one fact per purchase order line (SC.Data.PurchaseOrderLine): the supplier, the
/// part, the requested delivery day and where the order stands on the as-of date (Closed, Past due,
/// Due in 7 days, Later). "Due in 7 days" holds the orders at stake that the supplier call is about
/// (the same window as <class>HRCT.Metrics</class>). Rebuilt when the as-of date changes.
Class HRCT.Cube.PurchaseOrderRisk Extends %DeepSee.CubeDefinition [ DependsOn = (HRCT.AsOf, HRCT.Metrics) ]
{

/// Rebuild when the as-of date changes.
Parameter ASOFDEPENDENT = 1;

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="HRCTPurchaseOrderRisk" displayName="Purchase orders due (as-of date)"
  sourceClass="SC.Data.PurchaseOrderLine" countMeasureName="%COUNT" defaultListing="Lines">
  <dimension name="Supplier" displayName="Supplier" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Supplier"
        sourceExpression="##class(HRCT.Metrics).Lookup(&quot;supplierName&quot;,##class(HRCT.Metrics).Lookup(&quot;orderSupplier&quot;,%source.purchaseOrderId))" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Due" displayName="Due" type="data">
    <hierarchy name="H1">
      <level name="Window" displayName="Due"
        sourceExpression="##class(HRCT.Metrics).DueWindow(%source.purchaseOrderId)"/>
    </hierarchy>
  </dimension>
  <dimension name="DueDay" displayName="Requested delivery day" type="data">
    <hierarchy name="H1">
      <level name="Day" displayName="Day"
        sourceExpression="##class(HRCT.Metrics).DueDay(%source.purchaseOrderId)" nullReplacement="Closed"/>
    </hierarchy>
  </dimension>
  <dimension name="Product" displayName="Part" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Part"
        sourceExpression="##class(HRCT.Metrics).Lookup(&quot;productName&quot;,%source.productId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <measure name="Units" displayName="Units" sourceProperty="quantity" aggregate="SUM" type="number"/>
  <measure name="Value" displayName="Value (USD)" sourceProperty="value" aggregate="SUM" type="number"/>
  <listing name="Lines" displayName="Purchase order lines" fieldList="uid,purchaseOrderId,productId,quantity"/>
</cube>
}

}
