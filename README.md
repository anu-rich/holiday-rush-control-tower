# Holiday Rush Control Tower

23 of the 140 store orders due to ship by Monday cannot be packed, because 50 packs of candy canes are missing.
Control Tower shows Sam which orders, which trucks can still bring the missing packs, whom to call, and who could deliver instead.

[![CI](https://github.com/anu-rich/holiday-rush-control-tower/actions/workflows/ci.yml/badge.svg)](https://github.com/anu-rich/holiday-rush-control-tower/actions/workflows/ci.yml)
![IPM module 1.2.0](https://img.shields.io/badge/IPM_module-1.2.0-blue) ![MIT](https://img.shields.io/badge/licence-MIT-green)

**[Online demo](https://holiday-rush.developer.iris-cloud.app/)** (no login) ·
[Video](https://youtu.be/bODyhFvyi04) · [For judges](#for-judges-three-minutes) · [Install](#install) · [Bonus table](#bonus-table) ·
[Open Exchange](https://openexchange.intersystems.com/package/Holiday-Rush-Control-Tower-3) · [How this was built](#how-this-was-built)

![Sam's page: what stops today's orders, five figures, and the list for today](docs/control-tower.png)

## TL;DR

- Sam, CrunchCo's warehouse manager, opens one page and sees which orders for the next ship day cannot be packed, whom to call today and what can leave now.
- It covers all three problems of the contest (late suppliers, expiring stock, damp air) and its four tasks.
- Every line is an issue in InterSystems Supply Chain Orchestrator (SCO). Sam closes it with a note, and SCO keeps the note.
- Where another supplier can step in, the page names it, with days and price. That spare capacity is this entry's own, made-up dataset; the rest is the contest's data and recorded weather.
- Three commands install it in about four minutes: clone, `cd`, `docker compose up -d --build --wait`.

## For judges: three minutes

1. Open the [online demo](https://holiday-rush.developer.iris-cloud.app/). The first sentence says what is wrong today.
2. Read line 1 under "Today": 23 orders, one missing part, the overdue truck, the next truck that can still bring it, and as the last resort the supplier who can send 50 in two days.
3. Press **Open the supplier call** on that line: the supplier's overdue truck, its deliveries against both dates, what is due, and the calls in order.
4. Press **Close the SCO issue with this note**. Back on Sam's page the call stands under "Handled today". It is the same issue in SCO, closed with your note. (In the online demo it opens again after 10 minutes.)
5. Press **How this is computed** under any figure.

## Where each criterion is answered

| Criterion | Where |
|---|---|
| Complexity | [`HRCT.Metrics`](src/HRCT/Metrics.cls) (`Packing`): orders, recipes, lots, trucks and backup suppliers in one answer; [`HRCT.Actions`](src/HRCT/Actions.cls): issues that SCO raises from Business KPIs, and the application's follow-up issues when a condition comes back |
| Clarity of instructions | [Install](#install): three commands; [CI](https://github.com/anu-rich/holiday-rush-control-tower/actions) runs exactly these on a clean machine with every push to `main` |
| Developer experience | [`streamlit/irisbi.py`](streamlit/irisbi.py): IRIS BI dashboards in Streamlit through the REST API (community idea DPI-I-710); a [REST API](docs/REFERENCE.md#rest-api); `zpm "install holiday-rush-control-tower"` |
| Applicability | [Sam's three problems](#sams-three-problems); the figures are checked against the raw files by [`tests/py/oracle.py`](tests/py/oracle.py) |
| Usability | the [online demo](https://holiday-rush.developer.iris-cloud.app/), no login; [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes) |

## Sam's three problems

| Problem (contest task) | What Sam gets | SCO features |
|---|---|---|
| Late suppliers (1) | the overdue truck that stops orders, whom to call, who can deliver instead; on-time rate against the promised and the requested date | Analytics cubes, Business KPIs, Issue Management |
| Expiring stock (2) | which lots to ship first, by which day, and which to pull; an API for the next lot to pick | inventory data, IRIS REST, Business KPI |
| Damp air (3) | the damp hours of the weekend and the goods at risk; one issue per damp spell | Data Integration service, custom object, Business KPI, Issue Management |
| One screen (4) | this page, and an IRIS BI dashboard that also runs in Streamlit | cubes, KPIs, dashboard |

More from the same author: [FEFO Picker](https://github.com/anu-rich/sco-fefo-picker) goes deep into expiring stock, from the shelf to the
truck at the dock; [Humidity Guard](https://github.com/anu-rich/sco-humidity-guard) into damp nights. Each installs on its own; they use
the same port and an empty SCO instance, so run one at a time.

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
measured in this repository's CI. On a slower connection the first pull of the SCO image takes longer;
later starts take well under a minute. The build downloads the contest dataset (17 files, 30,938 rows)
from the contest's setup repository at a pinned commit, checks the SHA-256 of each file, loads it with
this application's own dataset into SCO's data model, and builds the cubes. `docker compose down` stops
everything; the next `up` starts fresh.

Four containers run: `sco` (SCO with this application), `webgateway` (the web server), `weather` (replays
the recorded weather of the snapshot weekend) and `streamlit` (the supplier call and the IRIS BI
dashboards, on this computer only).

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
| Which store orders can be packed (REST) | http://localhost:52773/hrct/api/v1/packing |
| Call sheet of a supplier (REST) | http://localhost:52773/hrct/api/v1/suppliers/SUP-0003 |
| Tiles (REST) | http://localhost:52773/hrct/api/v1/tiles |
| Next lot to pick (REST) | http://localhost:52773/hrct/api/v1/items/PART003/next-lot |
| SCO issue raised for the missing part | http://localhost:52773/api/SC/scdata/v1/issues?triggerObjectId=HRCTPartsBlocking |
| SCO issues raised by the supplier KPI | http://localhost:52773/api/SC/scdata/v1/issues?triggerObjectId=HRCTSuppliersToCall |
| The own dataset in SCO's Data API | http://localhost:52773/api/SC/scdata/v1/productioncapacities |
| SCO Business KPI value | http://localhost:52773/api/SC/scbi/v1/kpi/values/HRCTSupplierLatePromisedPct |
| IRIS BI dashboard | http://localhost:52773/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=HRCT/Control%20Tower.dashboard |
| IRIS BI REST API: the dashboard's definition | http://localhost:52773/api/deepsee/v3/SC/Data/GetDashboard/HRCT/Control%20Tower.dashboard |
| IRIS BI User Portal | http://localhost:52773/csp/sc/_DeepSee.UserPortal.Home.zen |
| SCO production (Interoperability) | http://localhost:52773/csp/sc/EnsPortal.ProductionConfig.zen?$NAMESPACE=SC |
<!-- /ci:urls -->

## Sam's Monday in 5 minutes

The data is CrunchCo's snapshot of Friday, December 11, 2026. Everything below is computed for that date,
orders are packed for the next working day, Monday, December 14, and the weather is the recorded weather
of that weekend (see [the as-of date](docs/REFERENCE.md#the-as-of-date) for other dates and live weather).

1. **Read the first sentence.** "23 of the 140 store orders due to ship by Monday cannot be packed: 50
   Candy Canes (12 ct) are missing." Below it, the ways out in order: shipment `d9882c88` from Cocoa Ridge
   Chocolatiers carries 440 and was promised for Dec 9, call them first; shipment `a4d7b9fc` from Golden
   Oven Bakery carries 430 and is promised for today (carrier's ETA Dec 13); the last resort, if neither
   will be here by Monday, is North Pole Confections, 50 in 2 days for USD 132: order by Saturday.
2. **Five figures** answer "how are we doing?":
   - supplier deliveries that kept the promised date: **59.6 %** (994 of 1,667). Against the date CrunchCo
     asked for it is 82.8 %, and there two suppliers stand out: Prairie Crunch Snacks (40.4 % late) and
     Golden Oven Bakery (36.3 %). All six miss their own promise about equally often (33 to 44 % of
     deliveries), so the promise does not tell them apart; the date asked does;
   - stock that expires within 21 days and can no longer ship to stores: **52.6 %** of units (64,569 of
     122,783), plus 5,091 units already expired;
   - store orders due to ship by Monday: **23** of 140 cannot be packed (117 can);
   - revenue of store orders to date: **USD 361,968** by basket; Fireside Snack Box is above its plan;
   - damp air: **19** damp hours (85 % relative humidity or more) by Monday evening, 17 of them in a row from Monday, 01:00.
3. **Read "Today", top down.** The list starts with what stops today's baskets; every amount says what it is:
   1. **23 store orders wait for 50 Candy Canes** (USD 1,975 of baskets still to ship). All ten trucks
      that carry them are looked at. Named: the overdue one (Cocoa Ridge, 440, promised for Dec 9, 55 km
      away, call them first) and the next one (Golden Oven, 430, promised for today, carrier's ETA Dec 13,
      98 km away); four more are promised by Monday. Last resort, if neither will be here by Monday: North
      Pole Confections, 50 in 2 days for USD 132; order by Saturday.
   2. **Pack the 82 late store orders today; chase 87 that are on trucks**: stock covers all 82; the
      87 are with UPS (36), DHL (26) and FedEx (25), 70 past the carrier's ETA.
   3. **Call Cocoa Ridge Chocolatiers**, about that truck. Its record is good (10.5 % late); the call is
      for the candy canes.
   4. Call Golden Oven Bakery, and ask about its truck with the candy canes too: 106 of 292 deliveries
      late (36.3 %), 18 purchase orders due Dec 12-18 (USD 56,785). If they cannot confirm: North Pole Confections can cover 3,220 units, Ribbon & Box
      Packaging 3,110.
   5. Call Prairie Crunch Snacks: 108 of 267 late (40.4 %), 17 orders due (USD 54,180).
   6. Damp air for 19 h, 17 of them in a row from Monday 01:00: move cookies, candy and snacks away from
      the dock doors.
   7. Ship 3 lots today and 2 more by Tuesday; pull 8 expired lots. The three (USD 19,701) have their last
      day today: on Monday no store takes them. USD 369,162 of stock can no longer go to stores: expired,
      or too close to expiry.
   8. Raise the demand plan for Fireside Snack Box: 63 units are booked for the next 28 days, the plan has 42.
4. **Decide whom to call.** "Open the supplier call" on line 1 opens the Streamlit page for Cocoa Ridge
   (http://localhost:8501/?supplier=SUP-0003). From IRIS BI, through its REST API: the deliveries by
   arrival day, the orders due by part, and who can cover each part (spare capacity, lead time, price,
   late share). The overdue shipment and the calls in order, with each backup's record against both
   dates, come from the application's own API. The page for Golden Oven Bakery shows its truck the same way.

   ![The supplier call in Streamlit](docs/streamlit-supplier-call.png)
5. **Act and close.** Sam writes what was agreed in the note box and closes the SCO issue with it. SCO
   keeps the note as the issue's resolution; the line moves to "Handled today".
6. **Check a number, go deeper.** Each figure and line links to [how it is computed](web/how.html); each
   tile shows an SCO Business KPI on the same data, for example `HRCTSupplierLatePromisedPct` = 41 % (673
   of 1,667; SCO rounds percentages up). The IRIS BI dashboard breaks the cubes down by supplier, product,
   store and carrier, in the IRIS BI portal or drawn in Streamlit at http://localhost:8501/dashboards.
   A picker's handheld asks the REST API which lot to take: `GET /hrct/api/v1/items/PART003/next-lot`
   answers lot `111f92ef…`, 31 days left; expired lots and lots within 21 days of expiry are skipped.

## What is technically interesting

- **Which orders cannot be packed.** `HRCT.Metrics.Packing` joins five things SCO holds separately: store
  orders and what has shipped of each line, basket recipes (BOM), lots with their expiry, supply shipments
  with their promised date and last position, and spare supplier capacity. Orders are served oldest first,
  all parts or none. The answer names the part, the trucks and the replacement; SCO holds one issue for the part.
- **Every line is one SCO issue.** Five Business KPIs with issue generation run on small IRIS BI cubes
  whose facts are the things to act on: parts and baskets (`HRCTBasketPlan`), suppliers
  (`HRCTSupplierRisk`) and the warehouse (`HRCTSiteRisk`). SCO's per-minute task raises an issue when a
  subject starts to qualify and closes it when it stops. Closing a line calls SCO's
  `POST /scbi/v1/closeissue/{uid}` with the note, which SCO keeps as the `resolutionNote`.
- **Damp weather is an external event, from outside IRIS.** A Data Integration service, added to SCO's
  production by code, fetches hourly humidity and stores it as records of the custom object
  `HumidityReading`, created through SCO's Data Model API. Three damp hours open an issue through SCO's
  Data API; a drier forecast closes it.
- **IRIS BI in Streamlit, through the IRIS BI REST API.** `streamlit/irisbi.py` reads dashboards, runs
  pivot tables, KPIs and MDX, drills through to the source records and lists filter members
  (see [Community Idea](#community-idea-run-iris-bi-from-streamlit)).
- **An own dataset in SCO's own data model.** The spare capacity that suppliers confirmed for the rush is
  loaded into SCO's standard object `ProductionCapacity` (empty in the contest data), served by SCO's Data
  API and read by a cube.
- **Numbers that do not drift.** Every "today" is computed for one as-of date (2026-12-11 by default), so
  judges see the same figures on any day. `PUT /hrct/api/v1/as-of` replays another day in seconds.
- **Tested against the raw data.** CI follows this README on a clean runner, checks every URL above, runs
  the ObjectScript unit tests (with one run of `SC.Tasks.MasterTask` that must finish without an error),
  the Streamlit pages headless, and Python tests that compare the API, SCO's KPIs and IRIS BI's REST
  answers with a separate program that reads the CSV files.

## Community Idea: Run IRIS BI from Streamlit

[DPI-I-710 "Run IRIS BI from Streamlit"](https://ideas.intersystems.com/ideas/DPI-I-710) asks for
support to run IRIS BI analyses and dashboards in Streamlit apps. InterSystems answered that the
community can build it on the IRIS BI REST APIs; this application does.

**What is built.** A `streamlit` container that talks to IRIS BI only through its REST API
(`/api/deepsee/v3/SC`):
- `streamlit/irisbi.py`: a small client, standard library only, for `Info/Dashboards`, `Info/Pivots`,
  `Info/FilterMembers`, `Data/GetDashboard`, `Data/GetPivot`, `Data/PivotExecute`, `Data/MDXExecute`,
  `Data/KPIExecute` and `Data/MDXDrillthrough`;
- `streamlit/pages/dashboards.py`: the dashboards saved in the namespace, each drawn from its own
  definition: widgets in their grid rows; pivot-table widgets run on the server; KPI widgets run with
  `Data/KPIExecute`; bar, column, line and pie widgets as charts, other types as tables; "apply filter"
  controls as select boxes whose members come from IRIS BI;
- `streamlit/pages/supplier_call.py`: Sam's decision page, built on four cubes.

**Try it.** http://localhost:8501/?supplier=SUP-0003 (Cocoa Ridge Chocolatiers) and
http://localhost:8501/dashboards (choose a carrier in the Carrier filter).

![The HRCT/Control Tower dashboard drawn in Streamlit from its IRIS BI definition](docs/streamlit-dashboard.png)

**Not covered.** Widgets fed by anything other than a pivot table or a KPI, and widgets without a data
source, are named on the page but not drawn; meters, scorecards and maps appear as tables; controls other
than "apply filter" are skipped; the app only reads IRIS BI; it signs in with one account from
`docker-compose.yml` rather than each user's. Behaviours of this IRIS version that the client handles:
`Data/PivotExecute` ignores `FILTERS`, so a filtered widget runs its pivot's MDX through
`Data/MDXExecute`; errors come back as HTTP 200 with `Info.Error`.

## Power BI report

[`powerbi/Control Tower.pbix`](powerbi/Control%20Tower.pbix) opens with a double click in the free Power BI Desktop (Windows). The data is
inside; *Refresh* reads the online demo or your own installation again. Click a truck or a supplier and the page follows; the button at
the top right opens the supplier's call sheet. [How to open it, and how it was checked](powerbi/README.md).

![Power BI: 23 of 140 store orders cannot be packed, the trucks with the missing part, the orders that wait by store](powerbi/docs/1-today.png)

## Own dataset: spare supplier capacity

The contest data says who delivered late and what is due, but not who else could deliver a part. This
application adds that: [`data/capacity/productionCapacity.csv`](data/capacity/productionCapacity.csv),
66 records of the spare units a week that each supplier has confirmed for the holiday rush, per part,
with the lead time to the distribution center and the price per unit.

- **Where it goes:** into SCO's standard object `ProductionCapacity` (the facility is the supplier's
  site), loaded by the install step like the contest files. SCO's Data API serves it, the cube
  `HRCTSupplierCapacity` reads it.
- **How Sam uses it:** for the missing candy canes, after the trucks, `HRCT.Metrics` picks the supplier
  that can deliver them by the ship day (when nobody can, the earliest one within 7 days, marked as too
  late); for every part due from a supplier, the one to call if it cannot confirm. A backup was late on
  fewer than 20 % of its own deliveries against the date asked; among those, the one that covers the most units.
- **How it was made:** by [`tools/generate_capacity.py`](tools/generate_capacity.py) from the contest data
  and fixed rules with a seeded random generator, so every run gives the same file. The data is
  fictional, like the contest data. [data/capacity/README.md](data/capacity/README.md) has every rule.

## Bonus table

The technology bonuses this entry claims, in the Bonus Table template the organizers posted in the
comments to the contest's [technology bonus post](https://community.intersystems.com/post/technology-bonuses-intersystems-programming-contest-holiday-rush-supply-chain): a + in *Added* marks a claimed bonus,
and *Proof* says where to see it.

| Bonus Title | Proof | Added |
|---|---|:---:|
| Build Your Own Dataset | `data/capacity/productionCapacity.csv` in SCO's `ProductionCapacity` object, generated by `tools/generate_capacity.py`; see [Own dataset](#own-dataset-spare-supplier-capacity) | + |
| Business Intelligence Visualization | [`powerbi/`](powerbi/README.md): an interactive Power BI report on SCO's data, read through SCO's and this application's REST APIs; [`Control Tower.pbix`](powerbi/Control%20Tower.pbix) opens with a double click, the data is inside; see [Power BI report](#power-bi-report) | + |
| Embedded Python | `HRCT.Weather.Forecast.Fetch` (the weather sources), `python/hrct_fetch.py` through `HRCT.Data.Loader.Fetch` (dataset download and SHA-256 check), `python/hrct_dataset.py` (dataset mapping) | + |
| Docker Container Usage | `docker-compose.yml`, `Dockerfile`, `docker/`, `streamlit/Dockerfile`; the commands are in [Install](#install), and [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes) walks through a warehouse task | + |
| IPM Package Deployment | `zpm "install holiday-rush-control-tower"` from the community IPM registry, then `do ##class(HRCT.Setup).AfterStart()`; version 1.2.0 was installed from the registry into a fresh SCO container and checked by the `ipm-registry` workflow ([run 49009911708](https://github.com/anu-rich/holiday-rush-control-tower/actions/runs/49009911708)); see [IPM](docs/REFERENCE.md#ipm) | + |
| Online Demo | https://holiday-rush.developer.iris-cloud.app/ on InterSystems Developer Cloud, no login: Sam's page, the supplier call in Streamlit and the IRIS BI dashboard drawn live in Streamlit; closing a line with a note works, and the line opens again by itself after 10 minutes | + |
| Implement an InterSystems Community Idea | [DPI-I-710 Run IRIS BI from Streamlit](https://ideas.intersystems.com/ideas/DPI-I-710): `streamlit/`, http://localhost:8501/; see [Community Idea](#community-idea-run-iris-bi-from-streamlit) | + |
| Find a Bug in Supply Chain Orchestrator | reported by this entry's author, each with steps to reproduce: first, [sco-bug-reports#39](https://github.com/intersystems-community/sco-bug-reports/issues/39) (one issue KPI on a cube without a listing makes SC_MasterTask fail on every run); second, [sco-bug-reports#46](https://github.com/intersystems-community/sco-bug-reports/issues/46) (an in-transit supply shipment past its committed time stays OnTime in SupplyShipmentCube) | + |
| Complete the Survey | the contest's participant questionnaire, answered for this project on 2026-12-09 | + |
| First Article on Developer Community |  |  |
| Second Article on Developer Community |  |  |
| Video | [demo of Sam's Monday morning on YouTube](https://youtu.be/bODyhFvyi04), 2:31, recorded from the running application | + |

Total: 26 points (Build Your Own Dataset 3, Business Intelligence Visualization 3, Embedded Python 3, Docker Container Usage 2, IPM Package Deployment 2, Online Demo 2, Implement an InterSystems Community Idea 4, Find a Bug in Supply Chain Orchestrator 3, Complete the Survey 1, Video 3).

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

Project layout, the classes, the as-of date, the REST API and IPM: [docs/REFERENCE.md](docs/REFERENCE.md).

## Run the tests

<!-- ci:test -->
```bash
docker compose exec -T sco iris session IRIS -U SC "##class(HRCT.Setup).RunTests()"
docker compose exec -T streamlit python -m unittest discover -s tests -v
python3 -m unittest discover -s tests/py -v
```
<!-- /ci:test -->

The first command runs the ObjectScript unit tests inside the `sco` container (the figures for
2026-12-11, the cubes against SQL, the KPIs through SCO's API, the weather pipeline, and one
`SC.Tasks.MasterTask` run that must finish without an error). The second runs the Streamlit pages headless
inside the `streamlit` container. The third runs the Python tests: they call the REST API, SCO's APIs and
the IRIS BI REST API through the web server and compare the answers with `tests/py/oracle.py`, which
computes the numbers from the CSV files directly (it downloads them the first time, checking the same
SHA-256); they also close a line and change the as-of date. `BASE_URL`, `STREAMLIT_URL`, `IRIS_USER` and
`IRIS_PASSWORD` point them elsewhere.

## Demo video

https://youtu.be/bODyhFvyi04 (2:31) shows version 1.2.0. `.github/workflows/video.yml` (started from the
Actions tab) installs as above on a fresh GitHub-hosted runner and records Sam's Monday morning in the
application's own pages with a browser script (`.github/scripts/video.py`). It is recorded automatically
from the running application, with captions instead of a voice. The result is the workflow artifact
`demo-video` (H.264 MP4, 1280x720).

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Bind for 0.0.0.0:52773 failed: port is already allocated` | Another IRIS or SCO container uses the port. Stop it, or choose other ports: `WEB_PORT=52780 SUPERSERVER_PORT=1980 docker compose up -d --wait`, then use port 52780 in the URLs. Port 8501 (Streamlit) the same way: `STREAMLIT_PORT=8502`. |
| The machine has more than 20 CPU cores and IRIS does not start | The Community Edition's licence covers 20 cores. Docker Desktop, Settings, Resources: at most 20 CPUs (with WSL 2: `processors=16` in `.wslconfig`). IRIS also starts during the image build, so the limit must be set for Docker itself. We could not test this: we have no such machine. |
| The build stops with `Cannot download the contest dataset file ...` | The build could not reach raw.githubusercontent.com (no internet, a proxy, or a firewall). Allow it and build again, or download the 17 files of `dataset/` at commit `90f15b9` of [the contest's setup repository](https://github.com/isc-chlangle/sc-developer-contest-setup/tree/90f15b90705043aab2cd79092db925acc3604a62/dataset), put them into `data/contest/` and build again: files with the expected SHA-256 are used as they are. |
| `unknown flag: --wait` | Docker Compose is older than v2.1.1, or it is the old `docker-compose` (v1). Update Docker, or run `docker compose up -d --build` and wait until `docker compose ps` shows `healthy`. |
| The build log shows `WARNING: ... NOT registered with IPM` | The IPM registry could not be reached or `zpm "load"` failed, so the build compiled the sources directly. The application works; `zpm` does not know the module and the IPM unit test fails. Rebuild with access to pm.community.intersystems.com. |
| `--wait` ends with `container ... is unhealthy` | The start hook did not finish. Its log: `docker compose exec sco cat /tmp/hrct-after-start.log`. IRIS's log: `docker compose logs sco`. |
| You want today's real forecast | `AS_OF_DATE=today docker compose up -d --wait` (the dataset stays the snapshot), or `WEATHER_SOURCE=open-meteo` for live weather with the snapshot date. |
| The Streamlit page says "IRIS is not answering yet" | The `sco` container is still starting; reload when `docker compose ps` shows it `healthy`. |
| A line says "SCO is raising the issue" | SCO's issue task runs every minute; reload the page. |
| 401 Unauthorized | Use `superuser` / `SYS`. If you changed the password, set `SCO_API_USER` and `SCO_API_PASSWORD` (environment or `.env`) for the start hook and the Streamlit app, then `docker compose up -d --wait`. |
| The BI portal answers 403 | Analytics is off on `/csp/sc`; the install step turns it on. Rebuild: `docker compose up -d --build --wait`. |
| Windows: `/bin/sh^M` or similar errors | The files were checked out with CRLF line endings. `.gitattributes` prevents this for new clones; otherwise run `git config core.autocrlf false` and clone again. |

## Data sources and licences

- The CrunchCo contest dataset is not stored here: the install step downloads it from
  [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup),
  commit `90f15b9`, unchanged and checked against the SHA-256 list in `data/contest/dataset.json`; MIT
  licence (Copyright (c) 2026 InterSystems Corporation).
- `data/capacity/productionCapacity.csv`: this application's own dataset; fictional, MIT like this repository.
- `docker/weather/open-meteo-harrisburg.json`: hourly values for the warehouse location, 9 to 16 December
  2026, taken from the [Open-Meteo](https://open-meteo.com/) forecast API on 12 December 2026. Weather data
  by Open-Meteo.com, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Live weather comes from
  Open-Meteo (free API, non-commercial use) and the US National Weather Service (public domain); no keys.
- `python/hrct_dataset.py` and parts of `src/HRCT/Data/Loader.cls` are adapted from
  intersystems-community/sco-workbench (MIT); `docker/webgateway/CSP.conf` and `CSP.ini` come from
  intersystems-community/sco-community-setup-example (MIT). Commits, files and licence texts:
  [docs/REFERENCE.md](docs/REFERENCE.md#licences-of-what-is-not-ours-in-full).
- Everything else was written for this repository. Nothing from the SCO image is copied into it;
  [docs/REFERENCE.md](docs/REFERENCE.md#how-the-application-uses-sco) lists how the application uses SCO.

## How this was built

This entry was written by AI coding agents (Claude, Anthropic) working for the repository owner, who agreed to enter it in the contest and to publish it. Because an AI wrote it, nothing here should be taken on trust: the figures on the page are recomputed in CI from the raw CSV files by a separate program, the install runs from this README on a clean machine with every push to `main`, and separate review agents have checked the origin of the code.

### What went wrong and how it was solved

- **The first version answered the wrong question.** It ranked lines by money and said "No call needed" for the supplier
  whose overdue truck carried the missing candy canes. Version 1.2 computes which orders can be packed and starts the list there.
- **SCO raises an issue KPI's issue only once per record.** Once it is closed, the record never gets a new one, even when the
  condition comes back. The application raises a follow-up issue of the same shape through SCO's Data API, and SCO's task then
  keeps it open or closes it like its own.
- **One broken issue KPI stops SCO's issue task for every KPI** ([sco-bug-reports#39](https://github.com/intersystems-community/sco-bug-reports/issues/39)).
  Every cube behind an issue KPI has a listing, the definitions are checked before they are deployed, and CI runs
  `SC.Tasks.MasterTask` once and fails on any error.
- **`zpm "load"` runs the install step in a transaction, and SCO's per-minute task can lock the cubes over uncommitted rows.**
  The build of SCO's own cubes moved to a step after the commit.
- **SCO rounds percentage KPIs up to a whole percent.** The page shows the exact figures from its own API and the KPI value next to them.

## License

MIT, see [LICENSE](LICENSE). The contest dataset, downloaded at setup, keeps its own MIT licence.
