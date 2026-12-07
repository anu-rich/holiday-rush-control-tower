/// IRIS BI cube over the store orders (SC.Data.SalesOrder, one fact per order) with their delivery
/// risk on the as-of date: Closed, PastCommitted (not closed and committed before the as-of date),
/// DueToday, DueThisWeek, Later. Rebuilt when the as-of date changes.
Class HRCT.Cube.StoreOrderRisk Extends %DeepSee.CubeDefinition [ DependsOn = (HRCT.AsOf, HRCT.Metrics) ]
{

/// Rebuild when the as-of date changes.
Parameter ASOFDEPENDENT = 1;

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="HRCTStoreOrderRisk" displayName="Store order delivery risk (as-of date)"
  sourceClass="SC.Data.SalesOrder" countMeasureName="%COUNT">
  <dimension name="DeliveryRisk" displayName="Delivery risk" type="data">
    <hierarchy name="H1">
      <level name="Risk" displayName="Delivery risk"
        sourceExpression="##class(HRCT.Metrics).OrderRisk(%source.orderStatus,%source.committedDeliveryDate)"/>
    </hierarchy>
  </dimension>
  <dimension name="DaysLate" displayName="Days late" type="data">
    <hierarchy name="H1">
      <level name="Band" displayName="Days late"
        sourceExpression="##class(HRCT.Metrics).DaysLateBand(%source.orderStatus,%source.committedDeliveryDate)"
        nullReplacement="Not late"/>
    </hierarchy>
  </dimension>
  <dimension name="Customer" displayName="Store" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Store"
        sourceExpression="##class(HRCT.Metrics).Lookup(&quot;customerName&quot;,%source.customerId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Carrier" displayName="Carrier" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Carrier"
        sourceExpression="##class(HRCT.Metrics).Lookup(&quot;orderCarrier&quot;,%source.uid)" nullReplacement="Not shipped"/>
    </hierarchy>
  </dimension>
  <dimension name="Status" displayName="Order status" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Order status" sourceProperty="orderStatus" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <measure name="OrderValue" displayName="Order value (USD)" sourceProperty="orderValue" aggregate="SUM" type="number"/>
  <listing name="Orders" displayName="Orders" fieldList="uid,customerId,orderStatus,committedDeliveryDate,orderValue"/>
</cube>
}

}
