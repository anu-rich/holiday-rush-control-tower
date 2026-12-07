# Holiday Rush Control Tower

One page for Sam, the operations manager of CrunchCo's distribution center: the state of the
warehouse in five tiles and a ranked list of what to do today, each line with the money at stake
and closable as an issue in InterSystems Supply Chain Orchestrator (SCO).

![Sam's page: five tiles and the ranked Today list](docs/control-tower.png)

## TL;DR

- One page answers the contest's four tasks: Supplier Performance KPI, Next-Expiring Lot API, Humidity Alerts and Warehouse Dashboard (expiring stock, late store orders, revenue by basket against the demand plan).
- Instead of a wall of charts, a "Today" list ranks what to do by the money at stake: "Call Golden Oven Bakery: 106 of 292 deliveries late, 18 orders due Dec 12-18 (USD 56,785)".
- Every line is an SCO issue you close with a note, which SCO keeps: SCO's issue task raises the KPI issues; the app adds the damp-weather issue and follow-ups for recurring conditions through SCO's Data API.
- SCO features in use: data model and Data API, built-in and own IRIS BI cubes, 9 Business KPIs, Issue Management, a custom object fed by a Data Integration service in SCO's production, and an IRIS BI dashboard.
- `docker compose up -d --build --wait`, then open http://localhost:52773/hrct/ui/ (user `superuser`, password `SYS`); numbers are fixed to the dataset's date, 2026-12-11, and checked in CI against the raw CSV files.

## Contents

- [Install](#install)
- [Open](#open)
- [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes)
- [What is technically interesting](#what-is-technically-interesting)
- [Bonus table](#bonus-table)
- [Architecture](#architecture)
- [Run the tests](#run-the-tests)
- [Troubleshooting](#troubleshooting)
- [Data sources and licences](#data-sources-and-licences)
- [How this was built](#how-this-was-built)

## Install

Requirements: Docker Desktop (Windows, macOS) or Docker Engine 24+ with Docker Compose v2.1.1+ (the first
version with `up --wait`), about
4 GB of free memory and 8 GB of disk, and internet access for the first build (the SCO image is 1.6 GB
and comes from the InterSystems Container Registry without a login). Python 3.9+ only to run the API tests.

<!-- ci:install -->
```bash
git clone https://github.com/anu-rich/holiday-rush-control-tower.git
cd holiday-rush-control-tower
docker compose up -d --build --wait
```
<!-- /ci:install -->

The last command returns when everything is ready: about 3 to 4 minutes on a GitHub-hosted runner, measured
in this repository's CI (pulling the images, then building the image with the data). On a slower connection
the first pull of the SCO image (1.6 GB to download, 3.9 GB unpacked) takes longer; later starts take well
under a minute. The image build loads the contest dataset (17 files, 30,938 rows) into SCO's data model
and builds the cubes; each start then creates the humidity custom object, adds the forecast service to
SCO's production, stores a first forecast, deploys the Business KPIs and lets SCO raise the issues.
`docker compose down` stops it; the next `up` starts fresh.

## Open

Log in as `superuser` with password `SYS` (the Community Edition's default); the browser asks once.

<!-- ci:urls -->
| What | URL |
|---|---|
| Sam's page | http://localhost:52773/hrct/ui/ |
| How each number is computed | http://localhost:52773/hrct/ui/how.html |
| Today list (REST) | http://localhost:52773/hrct/api/v1/today |
| Tiles (REST) | http://localhost:52773/hrct/api/v1/tiles |
| Next lot to pick (REST) | http://localhost:52773/hrct/api/v1/items/PART003/next-lot |
| SCO issues raised by the supplier KPI | http://localhost:52773/api/SC/scdata/v1/issues?triggerObjectId=HRCTSuppliersToCall |
| SCO Business KPI value | http://localhost:52773/api/SC/scbi/v1/kpi/values/HRCTSupplierLatePct |
| IRIS BI dashboard | http://localhost:52773/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=HRCT/Control%20Tower.dashboard |
| IRIS BI User Portal | http://localhost:52773/csp/sc/_DeepSee.UserPortal.Home.zen |
| SCO production (Interoperability) | http://localhost:52773/csp/sc/EnsPortal.ProductionConfig.zen?$NAMESPACE=SC |
<!-- /ci:urls -->

## Sam's Monday in 5 minutes

The data is CrunchCo's snapshot of Friday, December 11, 2026; everything below is computed for that
date (see [the as-of date](#the-as-of-date)). The weather is live; with the recorded forecast shipped in
the repository the humidity line reads as shown.

1. **Open Sam's page.** No clicks needed. Five tiles answer "how are we doing?":
   - supplier deliveries on time or early against the requested time: **82.8 %** (286 of 1,667 arrived more than 8 h late; worst Prairie Crunch Snacks, 40.4 % late);
   - stock that expires within 21 days and can no longer ship to stores: **52.6 %** of units (64,569 of 122,783), plus 5,091 units already expired;
   - store orders past their committed delivery date: **89** (USD 9,643; 87 with carriers, 2 not shipped);
   - revenue of store orders to date: **USD 361,968** by basket, and for the next 28 days 638 of 5,230 planned units booked; Fireside Snack Box is already above its plan;
   - damp air: hours in the next 48 at 85 % relative humidity or more at the warehouse in Harrisburg, PA, with the hourly curve.
2. **Read "Today", top down.** The list is ranked by the money at stake:
   1. USD 369,162: pull 8 expired lots; 54 lots can no longer ship to stores; ship the 5 lots that leave the 21-day window this week first (named in the line).
   2. USD 152,221: damp air for 17 h (recorded forecast): move cookies, candy and snacks away from the dock doors.
   3. USD 56,785: **call Golden Oven Bakery**: 106 of 292 deliveries arrived more than 8 h after the requested time (36.3 %); 18 open purchase orders are due Dec 12-18, including 1,200 Gingerbread Cookies and 940 Gingerbread House Kits.
   4. USD 54,180: call Prairie Crunch Snacks: 108 of 267 late (40.4 %), 17 orders due, including 1,350 Butter Sugar Cookies and 1,190 Shortbread Tins.
   5. USD 9,643: chase 89 store orders past the committed date: UPS 36, DHL 26, FedEx 25 (70 already past the carrier's ETA); ship the 2 that have not left.
   6. USD 630: raise the demand plan for Fireside Snack Box: 63 units are booked to ship in the next 28 days, the plan has 42.
3. **Act and close.** After the call, Sam clicks "Close with a note" on the Golden Oven line and types
   what was agreed. The application closes the SCO issue with that note as its comment; the line moves
   to "Handled today" and is not raised again for the day.
4. **Check a number.** Each tile and line links to [how it is computed](web/how.html); each tile also shows
   the SCO Business KPI that measures the same thing inside SCO, for example `HRCTSupplierLatePct` = 18 %
   (286 of 1,667; SCO rounds percentages up).
5. **Go deeper when needed.** The IRIS BI dashboard breaks the same cubes down by supplier, product,
   store and carrier (the portal asks for the same login on its own form); the pickers' handheld asks the
   REST API which lot to take (`GET /hrct/api/v1/items/PART003/next-lot` answers lot `111f92ef…`, 31 days
   left; expired lots and lots within 21 days of expiry are skipped).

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
- **Damp weather is an external event.** A Data Integration service, added to SCO's production by code, fetches
  the hourly forecast every hour (Open-Meteo, then the US National Weather Service, then a recorded forecast)
  and stores it as records of the custom object `HumidityReading`, created through SCO's Data Model API. Three
  damp hours open an issue through SCO's Data API; a drier forecast closes it.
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
  error: one broken issue KPI stops SCO's issue processing for every KPI) and Python tests that compare the
  API and SCO's KPIs with an independent oracle computed from the CSV files.
- **SCO 1.7.3 pitfalls handled.** Every issue-KPI cube has a listing, KPI descriptions stay within the
  128 characters an issue can hold, custom-object descriptions stay within SCO's character allow-list,
  KPIs are deployed idempotently (POST or PUT), and exact percentages come from the REST API because SCO
  rounds percentage KPIs up.

## Bonus table

The technology bonuses this entry claims, with the names and points of the contest's
[technology bonus post](https://community.intersystems.com/post/technology-bonuses-intersystems-programming-contest-holiday-rush-supply-chain).

| Bonus | Points | Where to see it |
|---|---:|---|
| Docker Container Usage | 2 | `docker-compose.yml`, `Dockerfile`, `docker/`; the commands are in [Install](#install), and [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes) walks through a warehouse task |
| Embedded Python | 3 | `python/hrct_dataset.py` (dataset mapping), `HRCT.Weather.Forecast.Fetch` (weather sources) |

Total: 5 points.

## Architecture

```
 browser (Sam's page, BI dashboard)          GitHub Actions (README steps, tests)
        |                                                |
        v                                                v
 webgateway  (Apache + InterSystems Web Gateway, port 52773)
        |
        v
 sco  (SCO Community Edition 2026.1-1.7.3, namespace SC)
   /hrct/ui/, /hrct/api/v1/    page and REST API                 HRCT.API.Dispatch, HRCT.API.V1
   /api/SC/scdata|scbi|scmodel SCO Data, Analytics, Data Model APIs
   SC_Data.*                   contest dataset (Embedded Python mapping + LOAD DATA)  HRCT.Data.Loader
   HRCT.Metrics                the figures, by SQL, for the as-of date               HRCT.AsOf
   IRIS BI cubes               HRCTLotExpiry, HRCTStoreOrderRisk, HRCTSupplierRisk,
                               HRCTSiteRisk, HRCTBasketPlan, HRCTHumidity, and SCO's SupplyShipmentCube
   Business KPIs (9)           kpi/*.json, deployed through /scbi/v1/kpi/definitions  HRCT.KPI.Deploy
   Issue Management            4 issue KPIs + 1 external event; SC.Tasks.MasterTask raises and closes
   Production                  SC.Core.BP.SCDefaultProduction + "HRCT Humidity Forecast"  HRCT.Weather.Service
   Custom object               HumidityReading, created through /scmodel/v1/objects    HRCT.Weather.Setup
        |
        +--> Open-Meteo / api.weather.gov (hourly humidity; recorded fixture when offline)
```

| Class | Role |
|---|---|
| `HRCT.Metrics` | every figure, computed with SQL from SC_Data for the as-of date |
| `HRCT.Actions` | the ranked list, closing a line (SCO issue + note), the action states the cubes read |
| `HRCT.Tiles` | the five tiles and the SCO KPI values |
| `HRCT.Cube.*` | IRIS BI cubes; `runtime/HRCT/Cube/Humidity.cls` is compiled at start, once the custom object exists |
| `HRCT.Weather.Forecast`, `.Service`, `.Setup` | forecast fetch and storage, the production service, setup through SCO's APIs |
| `HRCT.AsOf` | the as-of date and calendar-day rules |
| `HRCT.Setup` | install step (IPM), container start hook, unit test runner, checks |

### Project layout

```
docker-compose.yml, Dockerfile, docker/   SCO image + this application, built in; Web Gateway
module.xml                                IPM module
src/HRCT/                                 ObjectScript classes (UDL) with Embedded Python methods
runtime/HRCT/Cube/Humidity.cls            humidity cube, compiled at start once the custom object exists
kpi/                                      the 9 Business KPI definitions (JSON)
model/HumidityReading.json                the custom object definition sent to SCO's Data Model API
dfi/                                      IRIS BI dashboard and pivots (DFI)
web/                                      Sam's page and "how this is computed"
python/                                   dataset mapping used by the loader (Embedded Python)
data/contest/, data/weather/              the contest dataset; the recorded forecast
tests/HRCT/Test/, tests/py/               ObjectScript unit tests; Python API tests and the CSV oracle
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
`WEATHER_SOURCE` (auto, open-meteo, nws or fixture) chooses the forecast.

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
| `GET /weather`, `POST /weather/refresh?source=` | the stored forecast; fetch now |
| `GET /health`, `GET /as-of`, `PUT /as-of`, `GET /dataset`, `GET /inventory/expiry`, `GET /python` | application state and the dataset |

```bash
curl -u superuser:SYS http://localhost:52773/hrct/api/v1/today
```

### IPM

`module.xml` makes the application an IPM module (`holiday-rush-control-tower`): the classes in `src/`,
the unit tests in `tests/`, and an install step (`HRCT.Setup.Activate`) that copies `web/`, `python/`,
`kpi/`, `model/`, `runtime/`, `dfi/` and `data/`, creates the web application, loads the data and builds
the cubes. The Docker build installs it with `zpm "load"`. On SCO Community Edition 2026.1-1.7.3, IPM must
be installed in `%SYS` and enabled in `SC` (installed straight into `SC`, it cannot load any module). If the
IPM registry cannot be reached or `zpm "load"` fails, the build compiles the sources directly so the
application still works, prints a warning that the module is NOT registered with IPM, and the IPM unit
test (and `/health`, field `ipm.registered`) shows it.

## Run the tests

<!-- ci:test -->
```bash
docker compose exec -T sco iris session IRIS -U SC "##class(HRCT.Setup).RunTests()"
python3 -m unittest discover -s tests/py -v
```
<!-- /ci:test -->

The first command runs the ObjectScript unit tests in `tests/HRCT/Test/` inside the container (the
figures for 2026-12-11, the cubes against SQL, the KPIs through SCO's API, the weather pipeline, and one
`SC.Tasks.MasterTask` run that must finish without an error). The second runs the Python tests: they call
the REST API and SCO's APIs through the web server and compare the answers with `tests/py/oracle.py`,
which computes every number from the CSV files directly; they also close a line and change the as-of date.
`BASE_URL`, `IRIS_USER` and `IRIS_PASSWORD` point them elsewhere.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Bind for 0.0.0.0:52773 failed: port is already allocated` | Another IRIS or SCO container uses the port. Stop it, or choose other ports: `WEB_PORT=52780 SUPERSERVER_PORT=1980 docker compose up -d --wait`, then use port 52780 in the URLs. |
| `unknown flag: --wait` | Docker Compose is older than v2.1.1, the first version with `up --wait`, or it is the old `docker-compose` (v1). Update Docker, or run `docker compose up -d --build` and wait until `docker compose ps` shows `healthy`. |
| The build log shows `WARNING: ... NOT registered with IPM` | The IPM registry could not be reached or `zpm "load"` failed, so the build compiled the sources directly. The application works; `zpm` does not know the module and the IPM unit test fails. Rebuild with access to pm.community.intersystems.com. |
| `--wait` ends with `container ... is unhealthy` | The start hook did not finish. Its log: `docker compose exec sco cat /tmp/hrct-after-start.log`. IRIS's log: `docker compose logs sco`. |
| The humidity tile says "recorded Open-Meteo forecast" | Neither weather service answered from the container (no internet, or a proxy); the recorded forecast is used. The service retries every hour. |
| A line says "SCO is raising the issue" | SCO's issue task runs every minute; reload the page. |
| 401 Unauthorized | Use `superuser` / `SYS`. If you changed the password, set `SCO_API_USER` and `SCO_API_PASSWORD` in `docker-compose.yml` for the start hook. |
| The BI portal answers 403 | Analytics is off on `/csp/sc`; the install step turns it on. Rebuild: `docker compose up -d --build --wait`. |
| Windows: `/bin/sh^M` or similar errors | The files were checked out with CRLF line endings. `.gitattributes` prevents this for new clones; otherwise run `git config core.autocrlf false` and clone again. |
| Start from scratch | `docker compose down`, then `docker compose up -d --build --wait`. |

## Data sources and licences

- `data/contest/`: the CrunchCo contest dataset from
  [isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup),
  commit `90f15b9`, unchanged, MIT licence (Copyright (c) 2026 InterSystems Corporation).
- `data/weather/open-meteo-harrisburg.json`: an hourly forecast for the warehouse location recorded from the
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
  `containers.intersystems.com/intersystems/webgateway:2026.1`, used as published. IPM 0.10.10 is downloaded
  from the community registry during the build.
- Everything else in this repository was written for it. Nothing from the SCO image is copied into or
  redistributed by this repository: the image is pulled from the InterSystems Container Registry when you
  install, and the application uses SCO as follows:
  - REST APIs: the Analytics API (KPI definitions and values, `kpiissues`, `closeissue`), the Data API
    (creating and reopening issues) and the Data Model API (creating the custom object
    `HumidityReading`, `updatecustomapi`);
  - SQL on the tables of SCO's data model (`SC_Data`): the install step loads the contest files with
    `LOAD DATA`, the application reads the tables, and the forecast service writes its hourly readings into
    `SC_Data.HumidityReading`, the table of the custom object created through the Data Model API;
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

MIT, see [LICENSE](LICENSE). The contest dataset keeps its own MIT licence (`data/contest/LICENSE`).
