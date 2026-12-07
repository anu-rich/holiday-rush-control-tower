/// IRIS BI cube with one fact per supply shipment (SC.Data.SupplyShipment): who delivered, on which
/// day, and how the arrival compares with the requested time on the as-of date (Late, On time,
/// Early, In transit; the 8-hour rule of <class>HRCT.Metrics</class>). SCO's SupplyShipmentCube
/// answers the same question against the wall clock and by month; this cube keeps the as-of date and
/// adds the arrival day, for the supplier call page. Rebuilt when the as-of date changes.
Class HRCT.Cube.SupplierDelivery Extends %DeepSee.CubeDefinition [ DependsOn = (HRCT.AsOf, HRCT.Metrics) ]
{

/// Rebuild when the as-of date changes.
Parameter ASOFDEPENDENT = 1;

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="HRCTSupplierDelivery" displayName="Supplier deliveries (as-of date)"
  sourceClass="SC.Data.SupplyShipment" countMeasureName="%COUNT" defaultListing="Deliveries">
  <dimension name="Supplier" displayName="Supplier" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Supplier"
        sourceExpression="##class(HRCT.Metrics).Lookup(&quot;supplierName&quot;,%source.supplierId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Delivery" displayName="Arrival vs requested time" type="data">
    <hierarchy name="H1">
      <level name="Status" displayName="Arrival"
        sourceExpression="##class(HRCT.Metrics).DeliveryStatus(%source.requestedTimeOfArrival,%source.actualTimeOfArrival)"/>
    </hierarchy>
  </dimension>
  <dimension name="ArrivalDay" displayName="Arrival day" type="data">
    <hierarchy name="H1">
      <level name="Day" displayName="Day"
        sourceExpression="##class(HRCT.Metrics).ArrivalDay(%source.actualTimeOfArrival)" nullReplacement="Not arrived"/>
    </hierarchy>
  </dimension>
  <dimension name="Carrier" displayName="Carrier" type="data">
    <hierarchy name="H1">
      <level name="Name" displayName="Carrier"
        sourceExpression="##class(HRCT.Metrics).Lookup(&quot;carrierName&quot;,%source.carrierId)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <measure name="Late" displayName="Late deliveries"
    sourceExpression="##class(HRCT.Metrics).IsLate(%source.requestedTimeOfArrival,%source.actualTimeOfArrival)" aggregate="SUM" type="integer"/>
  <measure name="HoursLate" displayName="Hours after the requested time (average)"
    sourceExpression="##class(HRCT.Metrics).HoursLate(%source.requestedTimeOfArrival,%source.actualTimeOfArrival)" aggregate="AVG" type="number"/>
  <listing name="Deliveries" displayName="Deliveries" fieldList="uid,supplierId,carrierId,requestedTimeOfArrival,actualTimeOfArrival"/>
</cube>
}

}
