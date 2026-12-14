# Architecture

```
 browser: Sam's page, BI portal          browser: Streamlit (127.0.0.1:8501)      GitHub Actions
        |                                         |                               (README steps, tests)
        |                                  streamlit  (Streamlit app)                    |
        |                                   IRIS BI REST API, the app's API,             |
        v                                   SCO Data API                                 v
 webgateway  (Apache + InterSystems Web Gateway, port 52773) <-----------+---------------+
        |
        v
 sco  (SCO Community Edition 2026.1-1.7.3, namespace SC)
   /hrct/ui/, /hrct/api/v1/    page and REST API                 HRCT.API.Dispatch, HRCT.API.V1
   /api/SC/scdata|scbi|scmodel SCO Data, Analytics, Data Model APIs
   /api/deepsee/v3/SC          IRIS BI REST API (dashboards, pivots, MDX, drill-through)
   SC_Data.*                   contest dataset (downloaded, Embedded Python mapping + LOAD DATA)
                               and the own dataset in ProductionCapacity       HRCT.Data.Loader
   HRCT.Metrics                the figures, by SQL, for the as-of date           HRCT.AsOf
   IRIS BI cubes               HRCTLotExpiry, HRCTStoreOrderRisk, HRCTSupplierRisk, HRCTSiteRisk,
                               HRCTBasketPlan, HRCTHumidity, HRCTSupplierDelivery,
                               HRCTPurchaseOrderRisk, HRCTSupplierCapacity, and SCO's SupplyShipmentCube
   Business KPIs (11)          kpi/*.json, deployed through /scbi/v1/kpi/definitions  HRCT.KPI.Deploy
   Issue Management            5 issue KPIs + 1 external event; SC.Tasks.MasterTask raises and closes
   Production                  SC.Core.BP.SCDefaultProduction + "HRCT Humidity Forecast"  HRCT.Weather.Service
   Custom object               HumidityReading, created through /scmodel/v1/objects    HRCT.Weather.Setup
        |
        +--> weather (container: the recorded weather over HTTP); Open-Meteo / api.weather.gov when live
```

Project layout, the classes, the as-of date, the REST API and IPM: [REFERENCE.md](REFERENCE.md).

## The contest's tasks and the SCO features behind them

| Task | SCO features |
|---|---|
| 1. Late suppliers | Analytics cubes, Business KPIs, Issue Management |
| 2. Expiring stock | inventory data, IRIS REST, Business KPI |
| 3. Damp air | Data Integration service, custom object, Business KPI, Issue Management |
| 4. One screen | cubes, KPIs, dashboard |

## What is technically interesting

- **Which orders cannot be packed.** `HRCT.Metrics.Packing` joins five things SCO holds separately: store
  orders and what has shipped of each line, basket recipes (BOM), lots with their expiry, supply shipments
  with their promised date and last position, and spare supplier capacity. Orders are served oldest first,
  all parts or none. The answer names the part, the trucks and the replacement; SCO holds one issue for the part.
- **What ships if more arrive, and what runs short next.** `HRCT.Metrics.WhatIf` has no rule of its own: it packs the
  same orders from the same lots once without and once with the units, for the next five ship days, and compares. So it
  finds the shortage behind the shortage (15 Gingerbread Cookies on Thursday once the candy canes are in, if nothing else
  arrives), the truck to ask about, the others that are promised by then, and the orders that an older order pushes back. An answer takes well under a second; the stock and the orders
  are read once for all five days.
- **Every line is one SCO issue.** Five Business KPIs with issue generation run on small IRIS BI cubes
  whose facts are the things to act on: parts and baskets (`HRCTBasketPlan`), suppliers
  (`HRCTSupplierRisk`) and the warehouse (`HRCTSiteRisk`). SCO's per-minute task raises an issue when a
  subject starts to qualify and closes it when it stops; the application adds follow-up issues when a condition comes
  back ([why](BUILD-NOTES.md#what-went-wrong-and-how-it-was-solved)). Closing a line calls SCO's
  `POST /scbi/v1/closeissue/{uid}` with the note, which SCO keeps as the `resolutionNote`.
- **Damp weather is an external event, from outside IRIS.** A Data Integration service, added to SCO's
  production by code, fetches hourly humidity and stores it as records of the custom object
  `HumidityReading`, created through SCO's Data Model API. Three damp hours open an issue through SCO's
  Data API; a drier forecast closes it.
- **IRIS BI in Streamlit, through the IRIS BI REST API.** `streamlit/irisbi.py` reads dashboards, runs
  pivot tables, KPIs and MDX, drills through to the source records and lists filter members
  (see [Run IRIS BI from Streamlit](STREAMLIT.md)).
- **An own dataset in SCO's own data model.** Spare supplier capacity, made up for this entry
  ([how](../data/capacity/README.md)), is loaded into SCO's standard object `ProductionCapacity` (empty in the
  contest data), served by SCO's Data API and read by a cube.
- **Numbers that do not drift.** Every "today" is computed for one as-of date (2026-12-11 by default), so
  judges see the same figures on any day. `PUT /hrct/api/v1/as-of` replays another day in seconds.
- **Tested against the raw data.** CI follows the README on a clean runner, asks every
  [address](INSTALL.md#addresses), runs the ObjectScript unit tests (with one run of `SC.Tasks.MasterTask` that must finish without an error),
  the Streamlit pages headless, and Python tests that compare the API, SCO's KPIs and IRIS BI's REST
  answers with a separate program that reads the CSV files.
