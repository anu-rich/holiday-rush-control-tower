# Holiday Rush Control Tower

One page for Sam, the operations manager of CrunchCo's distribution center: the state of the
warehouse in five tiles and a ranked list of what to do today, each line with the money at stake
and closable as an issue in InterSystems Supply Chain Orchestrator (SCO).

![Sam's page: five tiles and the ranked Today list](docs/control-tower.png)

## TL;DR

- One page answers the contest's four tasks: Supplier Performance KPI, Next-Expiring Lot API, Humidity Alerts and Warehouse Dashboard (expiring stock, late store orders, revenue by basket against the demand plan).
- Instead of a wall of charts, a "Today" list ranks what to do by the money at stake: "Call Golden Oven Bakery: 106 of 292 deliveries late, 18 orders due Dec 12-18 (USD 56,785)"; if they cannot confirm, North Pole Confections can cover 3,220 units.
- Every line is an SCO issue you close with a note, which SCO keeps; a Streamlit page that runs IRIS BI through its REST API (InterSystems Idea DPI-I-710) shows a supplier's late deliveries and orders at stake and ends in whom to call.
- SCO features in use: data model and Data API (plus an own dataset of supplier capacity in SCO's ProductionCapacity object), built-in and own IRIS BI cubes, 9 Business KPIs, Issue Management, a custom object fed by a Data Integration service, and an IRIS BI dashboard.
- `docker compose up -d --build --wait` (downloads the contest dataset, pinned and checked), then open http://localhost:52773/hrct/ui/ (`superuser` / `SYS`) and http://localhost:8501/; numbers are fixed to 2026-12-11 and checked in CI against the raw CSV files.
- Demo video (2:38, recorded automatically from the running application, captions, no voice-over): https://youtu.be/uKiHLGF21xE
- Online demo, nothing to install and no login: https://holiday-rush.developer.iris-cloud.app/ (InterSystems Developer Cloud; a line closed there opens again by itself after 10 minutes).

## Contents

- [Install](#install)
- [Open](#open)
- [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes)
- [What is technically interesting](#what-is-technically-interesting)
- [Community Idea: Run IRIS BI from Streamlit](#community-idea-run-iris-bi-from-streamlit)
- [Own dataset: spare supplier capacity](#own-dataset-spare-supplier-capacity)
- [Bonus table](#bonus-table)
- [Architecture](#architecture)
- [Run the tests](#run-the-tests)
- [Demo video](#demo-video)
- [Troubleshooting](#troubleshooting)
- [Data sources and licences](#data-sources-and-licences)
- [How this was built](#how-this-was-built)

## Install

Requirements: Docker Desktop (Windows, macOS) or Docker Engine 24+ with Docker Compose v2.1.1+ (the first
version with `up --wait`), about 4 GB of free memory and 9 GB of disk, and internet access for the
first build: the SCO image (1.6 GB) comes from the InterSystems Container Registry without a login, the
Python base image and Streamlit's packages from Docker Hub and PyPI, and the contest dataset (4.6 MB)
from GitHub. No step needs `sudo` beyond what Docker itself needs. Python 3.9+ only to run the API tests.

<!-- ci:install -->
```bash
git clone https://github.com/anu-rich/holiday-rush-control-tower.git
cd holiday-rush-control-tower
docker compose up -d --build --wait
```
<!-- /ci:install -->

The last command returns when everything is ready: about 3 to 4 minutes on a GitHub-hosted runner,
measured in this repository's CI (pulling the images, then building them). On a slower connection the
first pull of the SCO image (1.6 GB to download, 3.9 GB unpacked) takes longer; later starts take well
under a minute. The image build downloads the contest dataset (17 files, 30,938 rows) from the contest's
setup repository at a pinned commit, checks the SHA-256 of each file, and loads it, together with this
application's own dataset, into SCO's data model; then it builds the cubes. Each start creates the
humidity custom object, adds the forecast service to SCO's production, stores a first forecast, deploys
the Business KPIs and lets SCO raise the issues. If GitHub cannot be reached, the build stops and says
what to do (see [Troubleshooting](#troubleshooting)). `docker compose down` stops everything; the next
`up` starts fresh.

Four containers run: `sco` (SCO with this application), `webgateway` (the web server), `weather` (replays
a recorded forecast when the weather services do not answer) and `streamlit` (the supplier call and the
IRIS BI dashboards, on this computer only).

## Open

Log in as `superuser` with password `SYS` (the Community Edition's default); the browser asks once.
The Streamlit pages need no login: the app signs in to IRIS itself and listens on 127.0.0.1 only.

<!-- ci:urls -->
| What | URL |
|---|---|
| Sam's page | http://localhost:52773/hrct/ui/ |
| Supplier call (Streamlit, IRIS BI REST API) | http://localhost:8501/ |
| IRIS BI dashboards in Streamlit | http://localhost:8501/dashboards |
| How each number is computed | http://localhost:52773/hrct/ui/how.html |
| Today list (REST) | http://localhost:52773/hrct/api/v1/today |
| Call sheet of a supplier (REST) | http://localhost:52773/hrct/api/v1/suppliers/SUP-0002 |
| Tiles (REST) | http://localhost:52773/hrct/api/v1/tiles |
| Next lot to pick (REST) | http://localhost:52773/hrct/api/v1/items/PART003/next-lot |
| SCO issues raised by the supplier KPI | http://localhost:52773/api/SC/scdata/v1/issues?triggerObjectId=HRCTSuppliersToCall |
| The own dataset in SCO's Data API | http://localhost:52773/api/SC/scdata/v1/productioncapacities |
| SCO Business KPI value | http://localhost:52773/api/SC/scbi/v1/kpi/values/HRCTSupplierLatePct |
| IRIS BI dashboard | http://localhost:52773/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=HRCT/Control%20Tower.dashboard |
| IRIS BI REST API: the dashboard's definition | http://localhost:52773/api/deepsee/v3/SC/Data/GetDashboard/HRCT/Control%20Tower.dashboard |
| IRIS BI User Portal | http://localhost:52773/csp/sc/_DeepSee.UserPortal.Home.zen |
| SCO production (Interoperability) | http://localhost:52773/csp/sc/EnsPortal.ProductionConfig.zen?$NAMESPACE=SC |
<!-- /ci:urls -->

## Sam's Monday in 5 minutes

The data is CrunchCo's snapshot of Friday, December 11, 2026; everything below is computed for that
date (see [the as-of date](#the-as-of-date)). The weather is live; with the recorded forecast, which the
`weather` container replays, the humidity line reads as shown.

1. **Open Sam's page.** No clicks needed. Five tiles answer "how are we doing?":
   - supplier deliveries on time or early against the requested time: **82.8 %** (286 of 1,667 arrived more than 8 h late; worst Prairie Crunch Snacks, 40.4 % late);
   - stock that expires within 21 days and can no longer ship to stores: **52.6 %** of units (64,569 of 122,783), plus 5,091 units already expired;
   - store orders past their committed delivery date: **89** (USD 9,643; 87 with carriers, 2 not shipped);
   - revenue of store orders to date: **USD 361,968** by basket, and for the next 28 days 638 of 5,230 planned units booked; Fireside Snack Box is already above its plan;
   - damp air: hours in the next 48 at 85 % relative humidity or more at the warehouse in Harrisburg, PA, with the hourly curve.
2. **Read "Today", top down.** The list is ranked by the money at stake:
   1. USD 369,162: pull 8 expired lots; 54 lots can no longer ship to stores; ship the 5 lots that leave the 21-day window this week first (named in the line).
   2. USD 152,221: damp air for 17 h (recorded forecast): move cookies, candy and snacks away from the dock doors.
   3. USD 56,785: **call Golden Oven Bakery**: 106 of 292 deliveries arrived more than 8 h after the requested time (36.3 %); 18 open purchase orders are due Dec 12-18, including 1,200 Gingerbread Cookies and 940 Gingerbread House Kits. If they cannot confirm: North Pole Confections can cover 3,220 units of 5 parts within 2 days, Ribbon & Box Packaging 3,110 units of 5 parts.
   4. USD 54,180: call Prairie Crunch Snacks: 108 of 267 late (40.4 %), 17 orders due, including 1,350 Butter Sugar Cookies and 1,190 Shortbread Tins; backups North Pole Confections (3,730 units) and Ribbon & Box Packaging (3,200).
   5. USD 9,643: chase 89 store orders past the committed date: UPS 36, DHL 26, FedEx 25 (70 already past the carrier's ETA); ship the 2 that have not left.
   6. USD 630: raise the demand plan for Fireside Snack Box: 63 units are booked to ship in the next 28 days, the plan has 42.
3. **Decide whom to call.** "Open the supplier call" on the Golden Oven line opens the Streamlit page
   (http://localhost:8501/?supplier=SUP-0002). From IRIS BI, through its REST API: the deliveries by
   arrival day against the requested time, the 106 late ones, the orders at stake by part, and who can
   cover each part (spare capacity, lead time, price, the backup's own late share). It ends in the calls,
   in order: Golden Oven Bakery now; if they cannot confirm, North Pole Confections, then Ribbon & Box
   Packaging, then Cocoa Ridge Chocolatiers and Harvest Hollow Nut Co.
4. **Act and close.** After the call, Sam writes what was agreed in the note box (on the Streamlit page,
   or "Close with a note" on Sam's page) and closes the SCO issue with it. SCO keeps the note as the
   issue's resolution; the line moves to "Handled today" and is not raised again for the day.

   ![The supplier call in Streamlit](docs/streamlit-supplier-call.png)
5. **Check a number, go deeper.** Each tile and line links to [how it is computed](web/how.html); each
   tile also shows the SCO Business KPI that measures the same thing inside SCO, for example
   `HRCTSupplierLatePct` = 18 % (286 of 1,667; SCO rounds percentages up). The IRIS BI dashboard breaks the
   same cubes down by supplier, product, store and carrier, in the IRIS BI portal (which asks for the same
   login on its own form) or drawn in Streamlit at http://localhost:8501/dashboards, where its Carrier
   filter shows the late store orders a carrier still has. The pickers' handheld asks the REST API which
   lot to take (`GET /hrct/api/v1/items/PART003/next-lot` answers lot `111f92ef…`, 31 days left; expired
   lots and lots within 21 days of expiry are skipped).

   ![IRIS BI dashboard HRCT/Control Tower](docs/bi-dashboard.png)

## What is technically interesting

- **Every line is one SCO issue.** Four issue-enabled Business KPIs run on small IRIS BI cubes whose facts
  are the things to act on: suppliers (`HRCTSupplierRisk`), the warehouse location (`HRCTSiteRisk`) and
  baskets (`HRCTBasketPlan`). SCO's own per-minute task raises the first issue for each subject and closes it
  as "no longer valid" when the subject stops qualifying. The application itself creates two kinds of
  issues through SCO's Data API (`POST /scdata/v1/issues`): the damp-weather issue (an external event) and
  the follow-up issues for recurring conditions described below. Closing a line calls SCO's
  `POST /scbi/v1/closeissue/{uid}` with the note as the comment (SCO keeps it as the issue's
  `resolutionNote`), records it for the day and updates that one fact (`%ProcessFact`), so the line stays
  closed until the next as-of date.
- **Recurring conditions.** SCO 1.7.3 raises an issue KPI's issue only once per record: once it is closed,
  by hand or as "no longer valid", the record never gets a new one, even when the condition comes back.
  The application fills the gap with a follow-up issue of the same shape (trigger type KPI, raised through
  the Data API), which SCO's task then keeps open or closes like its own. A line closed directly in SCO
  counts as handled, with SCO's resolution note.
- **Damp weather is an external event, from outside IRIS.** A Data Integration service, added to SCO's
  production by code, fetches the hourly forecast every hour (Open-Meteo, then the US National Weather
  Service, then the `weather` container, which replays a recorded forecast with Open-Meteo's API) and stores
  it as records of the custom object `HumidityReading`, created through SCO's Data Model API. Three damp
  hours open an issue through SCO's Data API; a drier forecast closes it.
- **IRIS BI in Streamlit, through the IRIS BI REST API.** `streamlit/irisbi.py` reads dashboards
  (`Data/GetDashboard`: widgets, grid, filter controls), runs pivot tables, KPIs and MDX, drills through to
  the source records and lists filter members. The supplier call page combines four cubes into one
  decision; the dashboards page draws the dashboards saved in the namespace from their definitions, with
  the widgets fed by pivot tables or KPIs (see [Community Idea](#community-idea-run-iris-bi-from-streamlit)
  for exactly what it draws). Behaviours of this
  IRIS version observed in CI are handled: `Data/PivotExecute` ignores `FILTERS`, so a filtered widget runs
  its pivot's MDX through `Data/MDXExecute`; errors come back as HTTP 200 with `Info.Error`; a
  `NONEMPTYCROSSJOIN(A, B)` answer lists each tuple's members as B then A, so the pages ask for two axes.
- **An own dataset in SCO's own data model.** The spare capacity that suppliers confirmed for the rush is
  loaded into SCO's standard object `ProductionCapacity` (empty in the contest data), served by SCO's Data
  API, read by a cube, and turned into a backup for every part due from a supplier.
- **The contest dataset is downloaded, not shipped.** The install step fetches the 17 files from the
  contest's setup repository at a pinned commit and checks the SHA-256 of each (`python/hrct_fetch.py`,
  Embedded Python); a different file or a failed download stops the build with a message.
- **Numbers that do not drift.** SCO's built-in cubes compute "now" from the clock; this application computes
  every "today" for one as-of date (2026-12-11 by default) and rebuilds its cubes when it changes, so judges
  see the same figures on any day. `PUT /hrct/api/v1/as-of` replays another day in seconds.
- **SCO's own cube where it fits.** The supplier KPI uses the built-in `SupplyShipmentCube` (its
  `actualVsRequestedDelivery` dimension already buckets deliveries at plus or minus 8 hours); the
  application's own figures agree with it (286 of 1,667).
- **Money, not charts.** Stock is valued at each part's purchase price and baskets at their selling price,
  both derived from the dataset's own orders, so every line can be ranked by what is at stake.
- **Tested against the raw data.** CI follows this README on a clean runner, checks every URL above, runs
  the ObjectScript unit tests (including one run of `SC.Tasks.MasterTask` that must finish without an
  error: one broken issue KPI stops SCO's issue processing for every KPI), the Streamlit pages headless
  inside their container, and Python tests that compare the API, SCO's KPIs and IRIS BI's REST answers
  with an independent oracle computed from the CSV files.
- **SCO 1.7.3 pitfalls handled.** Every issue-KPI cube has a listing, KPI descriptions stay within the
  128 characters an issue can hold, custom-object descriptions stay within SCO's character allow-list,
  KPIs are deployed idempotently (POST or PUT), and exact percentages come from the REST API because SCO
  rounds percentage KPIs up.

## Community Idea: Run IRIS BI from Streamlit

[DPI-I-710 "Run IRIS BI from Streamlit"](https://ideas.intersystems.com/ideas/DPI-I-710) asks for
support to run IRIS BI analyses and dashboards in Streamlit apps. InterSystems answered that the
community can build it on the IRIS BI REST APIs; this application does.

**What is built.** A `streamlit` container (`streamlit/`, part of `docker-compose.yml`) that talks to IRIS
BI only through its REST API (`/api/deepsee/v3/SC`):
- `streamlit/irisbi.py`: a small client, standard library only, for `Info/Dashboards`, `Info/Pivots`,
  `Info/FilterMembers`, `Data/GetDashboard`, `Data/GetPivot`, `Data/PivotExecute`, `Data/MDXExecute`,
  `Data/KPIExecute` and `Data/MDXDrillthrough`, which turns the answers into tables, dashboards, widgets and
  filter controls;
- `streamlit/pages/dashboards.py`: the dashboards saved in the namespace, each drawn from its own
  definition. It opens on `HRCT/Control Tower` (or the one named in `?dashboard=`); IRIS's own
  `Ens/Analytics/ActivityVolumeAndDuration` is in the list too. What it draws:
  - the widgets in their grid rows, with their titles and side text;
  - a widget fed by a pivot table: the pivot run on the server (`Data/PivotExecute`, or its MDX through
    `Data/MDXExecute` when a filter is set);
  - a widget fed by a KPI: the KPI run on the server (`Data/KPIExecute`);
  - bar, column, line and pie widgets as charts, every other widget type (pivot tables, meters,
    scorecards and so on) as a table of the same data;
  - "apply filter" controls as select boxes whose members come from IRIS BI (`Info/FilterMembers`);
  - and, on a second tab, any saved pivot table run on its own;
- `streamlit/pages/supplier_call.py`: Sam's decision page, built on four cubes (`HRCTSupplierRisk`,
  `HRCTSupplierDelivery`, `HRCTPurchaseOrderRisk`, `HRCTSupplierCapacity`).

**How it helps Sam.** On Monday morning Sam picks a supplier and sees, from the warehouse's own BI
cubes, its deliveries by day against the requested time, the late ones, the purchase orders due this
week by part, and which other supplier can cover each part. The page ends in whom to call, in order,
and closes the supplier's SCO issue with Sam's note, so the decision is recorded where the issue lives.

**Try it.** http://localhost:8501/?supplier=SUP-0002 (Golden Oven Bakery) and
http://localhost:8501/dashboards (the `HRCT/Control Tower` dashboard; choose a carrier in its Carrier
filter). `docker compose exec -T streamlit python -m unittest discover -s tests -v` runs both pages
headless against the running application.

![The HRCT/Control Tower dashboard drawn in Streamlit from its IRIS BI definition](docs/streamlit-dashboard.png)

**Not covered.** Widgets fed by anything other than a pivot table or a KPI (a business metric, a
worksheet) and widgets without a data source (portlets) are named on the page but not drawn; meters,
scorecards and maps appear as tables, not in their own look; controls other than "apply filter" (for
example "set data source" or links to other dashboards) are skipped; the app only reads IRIS BI, it does
not save dashboards; it signs in to IRIS with one account from `docker-compose.yml` rather than each
user's.

## Own dataset: spare supplier capacity

The contest data says who delivered late and what is due, but not who else could deliver a part when a
supplier cannot confirm. This application adds that, as its own dataset:
[`data/capacity/productionCapacity.csv`](data/capacity/productionCapacity.csv), 66 records of the spare
units a week that each supplier has confirmed for the holiday rush, per part, with the lead time to the
distribution center and the price per unit.

- **Where it goes:** into Supply Chain Orchestrator's standard object `ProductionCapacity` (the facility is
  the supplier's site), loaded by the install step like the contest files. SCO's Data API serves it
  (`/api/SC/scdata/v1/productioncapacities`), the cube `HRCTSupplierCapacity` reads it.
- **How Sam uses it:** for every part due from a supplier, `HRCT.Metrics` picks a backup: another supplier
  with spare capacity for the part, a lead time of 7 days or less and fewer than 20 % of its own
  deliveries late, the one that covers the most units. The supplier lines of "Today", the call sheet
  (`GET /hrct/api/v1/suppliers/{id}`) and the Streamlit supplier call name these backups.
- **How it was made:** by [`tools/generate_capacity.py`](tools/generate_capacity.py) from the contest data
  and fixed rules with a seeded random generator, so every run gives the same file: spare units are 15 to
  50 % of what the supplier was ordered per week, the lead time follows the distance between the
  supplier's site and the distribution center (one day to pick and pack, one truck day per 800 km of
  road), the price is the contest's purchase price plus a 3 to 12 % rush premium. The data is fictional,
  like the contest data. [data/capacity/README.md](data/capacity/README.md) has every rule.
- **Tests:** `tests/py/test_capacity.py` regenerates the file and compares, and checks every row against
  the rules; `HRCT.Test.DatasetTest` checks the records in SCO; `HRCT.Test.MetricsTest`,
  `tests/py/test_api.py` and `tests/py/test_bi.py` check the backups and the cube against the oracle.

## Bonus table

The technology bonuses this entry claims, in the Bonus Table template the organizers posted in the
comments to the contest's [technology bonus post](https://community.intersystems.com/post/technology-bonuses-intersystems-programming-contest-holiday-rush-supply-chain): a + in *Added* marks a claimed bonus,
and *Proof* says where to see it.

| Bonus Title | Proof | Added |
|---|---|:---:|
| Build Your Own Dataset | `data/capacity/productionCapacity.csv` in SCO's `ProductionCapacity` object, generated by `tools/generate_capacity.py`; see [Own dataset](#own-dataset-spare-supplier-capacity) | + |
| Business Intelligence Visualization |  |  |
| Embedded Python | `HRCT.Weather.Forecast.Fetch` (the weather sources), `python/hrct_fetch.py` through `HRCT.Data.Loader.Fetch` (dataset download and SHA-256 check), `python/hrct_dataset.py` (dataset mapping) | + |
| Docker Container Usage | `docker-compose.yml`, `Dockerfile`, `docker/`, `streamlit/Dockerfile`; the commands are in [Install](#install), and [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes) walks through a warehouse task | + |
| IPM Package Deployment | `zpm "install holiday-rush-control-tower"` from the community IPM registry (version 1.1.0), then `do ##class(HRCT.Setup).AfterStart()`; installed into a fresh SCO container and checked by the `ipm-registry` workflow ([run 48264634537](https://github.com/anu-rich/holiday-rush-control-tower/actions/runs/48264634537)); see [IPM](#ipm) | + |
| Online Demo | https://holiday-rush.developer.iris-cloud.app/ on InterSystems Developer Cloud, no login: Sam's page, the supplier call in Streamlit and the IRIS BI dashboard drawn live in Streamlit; closing a line with a note works, and the line opens again by itself after 10 minutes | + |
| Implement an InterSystems Community Idea | [DPI-I-710 Run IRIS BI from Streamlit](https://ideas.intersystems.com/ideas/DPI-I-710): `streamlit/`, http://localhost:8501/; see [Community Idea](#community-idea-run-iris-bi-from-streamlit) | + |
| Find a Bug in Supply Chain Orchestrator | reported by this entry's author, each with steps to reproduce: first, [sco-bug-reports#39](https://github.com/intersystems-community/sco-bug-reports/issues/39) (one issue KPI on a cube without a listing makes SC_MasterTask fail on every run); second, [sco-bug-reports#46](https://github.com/intersystems-community/sco-bug-reports/issues/46) (an in-transit supply shipment past its committed time stays OnTime in SupplyShipmentCube) | + |
| Complete the Survey | the contest's participant questionnaire, answered for this project on 2026-12-09 | + |
| First Article on Developer Community |  |  |
| Second Article on Developer Community |  |  |
| Video | [demo of Sam's Monday morning on YouTube](https://youtu.be/uKiHLGF21xE), 2:38, recorded from the running application | + |

Total: 23 points (Build Your Own Dataset 3, Embedded Python 3, Docker Container Usage 2, IPM Package Deployment 2, Online Demo 2, Implement an InterSystems Community Idea 4, Find a Bug in Supply Chain Orchestrator 3, Complete the Survey 1, Video 3).

## Architecture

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
   HRCT.Metrics                the figures, by SQL, for the as-of date; backups  HRCT.AsOf
   IRIS BI cubes               HRCTLotExpiry, HRCTStoreOrderRisk, HRCTSupplierRisk, HRCTSiteRisk,
                               HRCTBasketPlan, HRCTHumidity, HRCTSupplierDelivery,
                               HRCTPurchaseOrderRisk, HRCTSupplierCapacity, and SCO's SupplyShipmentCube
   Business KPIs (9)           kpi/*.json, deployed through /scbi/v1/kpi/definitions  HRCT.KPI.Deploy
   Issue Management            4 issue KPIs + 1 external event; SC.Tasks.MasterTask raises and closes
   Production                  SC.Core.BP.SCDefaultProduction + "HRCT Humidity Forecast"  HRCT.Weather.Service
   Custom object               HumidityReading, created through /scmodel/v1/objects    HRCT.Weather.Setup
        |
        +--> Open-Meteo / api.weather.gov, else weather (container: the recorded forecast over HTTP)
```

| Class | Role |
|---|---|
| `HRCT.Metrics` | every figure, computed with SQL from SC_Data for the as-of date, and the backup for each part due |
| `HRCT.Actions` | the ranked list, the call sheet of a supplier, closing a line (SCO issue + note), the action states the cubes read |
| `HRCT.Tiles` | the five tiles and the SCO KPI values |
| `HRCT.Cube.*` | IRIS BI cubes; `runtime/HRCT/Cube/Humidity.cls` is compiled at start, once the custom object exists |
| `HRCT.Weather.Forecast`, `.Service`, `.Setup` | forecast fetch and storage, the production service, setup through SCO's APIs |
| `HRCT.AsOf` | the as-of date and calendar-day rules |
| `HRCT.Data.Loader` | downloads the contest dataset (pinned commit, SHA-256) and loads it and the own dataset |
| `HRCT.Setup` | install step (IPM), container start hook, unit test runner, checks |

### Project layout

```
docker-compose.yml, Dockerfile, docker/   SCO image + this application, built in; Web Gateway
docker/weather/                           the weather container: a recorded Open-Meteo forecast over HTTP
streamlit/                                the Streamlit app on the IRIS BI REST API (DPI-I-710), its tests
module.xml                                IPM module
src/HRCT/                                 ObjectScript classes (UDL) with Embedded Python methods
runtime/HRCT/Cube/Humidity.cls            humidity cube, compiled at start once the custom object exists
kpi/                                      the 9 Business KPI definitions (JSON)
model/HumidityReading.json                the custom object definition sent to SCO's Data Model API
dfi/                                      IRIS BI dashboard and pivots (DFI)
web/                                      Sam's page and "how this is computed"
python/                                   dataset download and mapping used by the loader (Embedded Python)
data/contest/                             the contest dataset's manifest: pinned commit, SHA-256 of each file
data/capacity/                            the own dataset (supplier capacity) and how it was made
tools/generate_capacity.py                the own dataset's generator
tests/HRCT/Test/, tests/py/               ObjectScript unit tests; Python tests and the CSV oracle
docs/                                     screenshots
```

### The as-of date

| Setting | Effect |
|---|---|
| `2026-12-11` (default) | the dataset snapshot date |
| any `YYYY-MM-DD` | that date |
| `today` | the container's current date; cubes are refreshed every night at 00:05 |

Set it before starting (`AS_OF_DATE=2026-12-18 docker compose up -d --wait`, or in a `.env` file), or
while running with `PUT /hrct/api/v1/as-of` and `{"value":"2026-12-18"}`. Expiry is counted in calendar
days: expired at 0 days left or fewer, too close to expiry to ship at 1 to 21, OK at 22 or more.
`WEATHER_SOURCE` (auto, open-meteo, nws or recorded) chooses the forecast; `recorded` always uses the
`weather` container.

### REST API

Base URL `http://localhost:52773/hrct/api/v1`, Basic authentication, JSON in and out; errors look like
`{"error":{"status":400,"message":"..."}}`.

| Method and path | Returns |
|---|---|
| `GET /today` | the ranked action list; each line has its money at stake and its SCO issue |
| `POST /actions/{uid}/close` | closes the line's SCO issue with `{"note":"..."}` as the comment |
| `GET /tiles` | the five tiles with exact figures |
| `GET /kpis` | this application's SCO Business KPI values, read through SCO's Analytics API |
| `GET /items/{item}/next-lot?asOf=` | the in-stock lot that expires next among lots that can still ship |
| `GET /suppliers/{id}` | a supplier's call sheet: deliveries, orders due, a backup for each part, the calls in order, its SCO issue |
| `GET /weather`, `POST /weather/refresh?source=` | the stored forecast; fetch now |
| `GET /health`, `GET /as-of`, `PUT /as-of`, `GET /dataset`, `GET /inventory/expiry`, `GET /python` | application state and the dataset |

```bash
curl -u superuser:SYS http://localhost:52773/hrct/api/v1/today
```

### IPM

Version 1.1.0 is on the community IPM registry (pm.community.intersystems.com). In the `SC` namespace of an SCO 2026.1 instance, with IPM installed in `%SYS` and `zpm "enable -community"` run in `SC`:

```
SC> zpm "install holiday-rush-control-tower"
SC> do ##class(HRCT.Setup).AfterStart()
```

`AfterStart` is the work of the container start hook; it calls SCO's REST API, at `http://webgateway` as `superuser`/`SYS` unless `SCO_REST_BASE`, `SCO_API_USER` and `SCO_API_PASSWORD` say otherwise, so the predefined passwords must not be expired. The install step needs an SCO instance whose SC_Data holds no other data. The install step downloads the contest dataset from GitHub. The `ipm-registry` workflow does exactly this in a fresh SCO container and then runs the README's checks ([run 48264634537](https://github.com/anu-rich/holiday-rush-control-tower/actions/runs/48264634537)); `ipm-package` checks the package on every push.

`module.xml` makes the application an IPM module (`holiday-rush-control-tower`): the classes in `src/`,
the unit tests in `tests/`, and an install step (`HRCT.Setup.Activate`) that copies `web/`, `python/`,
`kpi/`, `model/`, `runtime/`, `dfi/`, `data/contest/` (the manifest) and `data/capacity/`, creates the web
application, downloads the contest dataset, loads it and the own dataset, and builds the cubes. The
package holds no contest data. The Docker build installs it with `zpm "load"`. On SCO Community Edition 2026.1-1.7.3, IPM must
be installed in `%SYS` and enabled in `SC` (installed straight into `SC`, it cannot load any module). If the
IPM registry cannot be reached or `zpm "load"` fails, the build compiles the sources directly so the
application still works, prints a warning that the module is NOT registered with IPM, and the IPM unit
test (and `/health`, field `ipm.registered`) shows it.

## Run the tests

<!-- ci:test -->
```bash
docker compose exec -T sco iris session IRIS -U SC "##class(HRCT.Setup).RunTests()"
docker compose exec -T streamlit python -m unittest discover -s tests -v
python3 -m unittest discover -s tests/py -v
```
<!-- /ci:test -->

The first command runs the ObjectScript unit tests in `tests/HRCT/Test/` inside the `sco` container (the
downloaded files against their SHA-256, the figures and backups for 2026-12-11, the cubes against SQL, the
KPIs through SCO's API, the weather pipeline through the `weather` container, and one `SC.Tasks.MasterTask`
run that must finish without an error). The second runs the Streamlit pages headless (Streamlit's AppTest)
inside the `streamlit` container against the running application. The third runs the Python tests: they
call the REST API, SCO's APIs and the IRIS BI REST API through the web server and compare the answers with
`tests/py/oracle.py`, which computes every number from the CSV files directly (it downloads them the first
time, checking the same SHA-256); they also regenerate the own dataset, close a line and change the as-of
date. `BASE_URL`, `STREAMLIT_URL`, `IRIS_USER` and `IRIS_PASSWORD` point them elsewhere.

## Demo video

`.github/workflows/video.yml` (started from the Actions tab) installs exactly as above on a fresh GitHub-hosted runner and
records Sam's Monday morning in the application's own pages with a browser script
(`.github/scripts/video.py`): the tiles and the "Today" list, the supplier call in Streamlit, closing the
Golden Oven Bakery issue with a note, the line under "Handled today", and the IRIS BI dashboard in
Streamlit with its Carrier filter. Captions are burned in; there is no voice-over. The result is the
workflow artifact `demo-video` (H.264 MP4, 1280x720, under 5 minutes).

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Bind for 0.0.0.0:52773 failed: port is already allocated` | Another IRIS or SCO container uses the port. Stop it, or choose other ports: `WEB_PORT=52780 SUPERSERVER_PORT=1980 docker compose up -d --wait`, then use port 52780 in the URLs. Port 8501 (Streamlit) the same way: `STREAMLIT_PORT=8502`. |
| The build stops with `Cannot download the contest dataset file ...` | The build could not reach raw.githubusercontent.com (no internet, a proxy, or a firewall). Allow it and build again, or download the 17 files of `dataset/` at commit `90f15b9` of [the contest's setup repository](https://github.com/isc-chlangle/sc-developer-contest-setup/tree/90f15b90705043aab2cd79092db925acc3604a62/dataset), put them into `data/contest/` and build again: files with the expected SHA-256 are used as they are. |
| `unknown flag: --wait` | Docker Compose is older than v2.1.1, the first version with `up --wait`, or it is the old `docker-compose` (v1). Update Docker, or run `docker compose up -d --build` and wait until `docker compose ps` shows `healthy`. |
| The build log shows `WARNING: ... NOT registered with IPM` | The IPM registry could not be reached or `zpm "load"` failed, so the build compiled the sources directly. The application works; `zpm` does not know the module and the IPM unit test fails. Rebuild with access to pm.community.intersystems.com. |
| `--wait` ends with `container ... is unhealthy` | The start hook did not finish. Its log: `docker compose exec sco cat /tmp/hrct-after-start.log`. IRIS's log: `docker compose logs sco`. |
| The humidity tile says "Open-Meteo forecast recorded on 2026-12-01, replayed by the weather container" | Neither weather service answered from the container (no internet, or a proxy), so the `weather` container's recording is used. The service retries every hour. |
| The Streamlit page says "IRIS is not answering yet" | The `sco` container is still starting; reload when `docker compose ps` shows it `healthy`. |
| A line says "SCO is raising the issue" | SCO's issue task runs every minute; reload the page. |
| 401 Unauthorized | Use `superuser` / `SYS`. If you changed the password, set `SCO_API_USER` and `SCO_API_PASSWORD` (environment or `.env`) for the start hook and the Streamlit app, then `docker compose up -d --wait`. |
| The BI portal answers 403 | Analytics is off on `/csp/sc`; the install step turns it on. Rebuild: `docker compose up -d --build --wait`. |
| Windows: `/bin/sh^M` or similar errors | The files were checked out with CRLF line endings. `.gitattributes` prevents this for new clones; otherwise run `git config core.autocrlf false` and clone again. |
| Start from scratch | `docker compose down`, then `docker compose up -d --build --wait`. |

## Data sources and licences

- The CrunchCo contest dataset is not stored here: the install step downloads it from
  [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup),
  commit `90f15b90705043aab2cd79092db925acc3604a62`, folder `dataset/`, unchanged and checked against the
  SHA-256 list in `data/contest/dataset.json`; MIT licence (Copyright (c) 2026 InterSystems Corporation).
- `data/capacity/productionCapacity.csv`: this application's own dataset, generated for it by
  `tools/generate_capacity.py` from the contest data; fictional, under this repository's MIT licence.
- `docker/weather/open-meteo-harrisburg.json`: an hourly forecast for the warehouse location recorded from the
  [Open-Meteo](https://open-meteo.com/) forecast API on 2026-12-01. Weather data by Open-Meteo.com, licensed
  under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). At run time the application asks Open-Meteo
  and the [US National Weather Service API](https://www.weather.gov/documentation/services-web-api) (public
  domain); neither needs a key, and Open-Meteo's free API is for non-commercial use.
- `python/hrct_dataset.py`, and the schema queries, `LOAD DATA` statement and load diagnostics in
  `src/HRCT/Data/Loader.cls`: adapted (translated from TypeScript) from
  [intersystems-community/sco-workbench](https://github.com/intersystems-community/sco-workbench), commit
  `552b3cc`, files `backend/src/util/sc-data-mapping.ts` and `backend/src/iris/sc-data-load-ops.ts`, MIT licence,
  Copyright (c) 2026 InterSystems Corporation; the licence is in `python/LICENSE-sco-workbench` and each file
  names the parts it adapts.
- `docker/webgateway/CSP.conf` and `CSP.ini`: from
  [intersystems-community/sco-community-setup-example](https://github.com/intersystems-community/sco-community-setup-example),
  commit `6e01194`, MIT licence, Copyright (c) 2026 InterSystems Developer Community; that repository's licence
  is in `docker/webgateway/LICENSE`. The compose layout follows the same example.
- Images: `containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3` and
  `containers.intersystems.com/intersystems/webgateway:2026.1`, used as published; `python:3.12-slim` (Docker
  Official Image) for the `weather` and `streamlit` containers. IPM 0.10.10 is downloaded from the community
  registry during the build; Streamlit 1.45.1 (Apache 2.0) and the libraries pinned in
  `streamlit/requirements.txt` are installed from PyPI when the `streamlit` image is built. None of them is
  copied into this repository.
- Everything else in this repository was written for it. Nothing from the SCO image is copied into or
  redistributed by this repository: the image is pulled from the InterSystems Container Registry when you
  install, and the application uses SCO as follows:
  - REST APIs: the Analytics API (KPI definitions and values, `kpiissues`, `closeissue`), the Data API
    (creating and reopening issues; suppliers and carriers for the Streamlit app), the Data Model API
    (creating the custom object `HumidityReading`, `updatecustomapi`) and IRIS's BI REST API
    (`/api/deepsee/v3`) for the Streamlit app;
  - SQL on the tables of SCO's data model (`SC_Data`): the install step loads the contest files and the own
    dataset (into `SC_Data.ProductionCapacity`) with `LOAD DATA`, the application reads the tables, and the
    forecast service writes its hourly readings into `SC_Data.HumidityReading`, the table of the custom
    object created through the Data Model API;
  - SCO's task classes: the install step runs `SC.Core.Tasks.BuildCubes` once to build SCO's built-in cubes (as
    SCO's daily task does), and one unit test runs `SC.Tasks.MasterTask` once;
  - SCO's production: the start hook adds one business service, "HRCT Humidity Forecast", to
    `SC.Core.BP.SCDefaultProduction` with the Interoperability configuration classes (`Ens.Config.Production`,
    `SaveToClass`, `Ens.Director.UpdateProduction`);
  - SCO's built-in cube `SupplyShipmentCube` behind the KPI `HRCTSupplierLatePct`, and the IRIS BI portal for
    the dashboard.

## How this was built

The code, tests and documentation in this repository were written by AI coding agents (Claude, Anthropic) at the request of the repository owner.

## License

MIT, see [LICENSE](LICENSE). The contest dataset, downloaded at setup, keeps its own MIT licence.
