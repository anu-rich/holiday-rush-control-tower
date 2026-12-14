# Reference

Details that the [README](../README.md) leaves out: the project layout, the as-of date, the REST API, IPM,
exactly how the application uses Supply Chain Orchestrator (SCO), and the sources and licences of what is not ours.

## Project layout

```
docker-compose.yml, Dockerfile, docker/   SCO image + this application, built in; Web Gateway
docker/weather/                           the weather container: recorded Open-Meteo values over HTTP
streamlit/                                the Streamlit app on the IRIS BI REST API (DPI-I-710), its tests
module.xml                                IPM module
src/HRCT/                                 ObjectScript classes (UDL) with Embedded Python methods
runtime/HRCT/Cube/Humidity.cls            humidity cube, compiled at start once the custom object exists
kpi/                                      the 11 Business KPI definitions (JSON)
model/HumidityReading.json                the custom object definition sent to SCO's Data Model API
dfi/                                      IRIS BI dashboard and pivots (DFI)
web/                                      Sam's page and "how this is computed"
python/                                   dataset download and mapping used by the loader (Embedded Python)
data/contest/                             the contest dataset's manifest: pinned commit, SHA-256 of each file
data/capacity/                            the own dataset (supplier capacity) and how it was made
tools/generate_capacity.py                the own dataset's generator
tests/HRCT/Test/, tests/py/               ObjectScript unit tests; Python tests and the CSV oracle
docs/                                     the long tour, install and tests, architecture, Streamlit, build notes,
                                          this file; pictures, logo
```

| Class | Role |
|---|---|
| `HRCT.Metrics` | every figure, computed with SQL from SC_Data for the as-of date: packing, the what-if, suppliers, stock, store orders, baskets, backups |
| `HRCT.Actions` | the "Today" list and its first sentence, the sentences of the what-if, the call sheet of a supplier, closing a line (SCO issue + note), the action states the cubes read |
| `HRCT.Tiles` | the five tiles and the SCO KPI values |
| `HRCT.Cube.*` | IRIS BI cubes; `runtime/HRCT/Cube/Humidity.cls` is compiled at start, once the custom object exists |
| `HRCT.Weather.Forecast`, `.Service`, `.Setup` | forecast fetch and storage, the production service, setup through SCO's APIs |
| `HRCT.AsOf` | the as-of date and calendar-day rules |
| `HRCT.Data.Loader` | downloads the contest dataset (pinned commit, SHA-256) and loads it and the own dataset |
| `HRCT.Setup` | install step (IPM), container start hook, unit test runner, checks |

## The as-of date

SCO's built-in cubes compute "now" from the clock. This application computes every "today" for one as-of date
and rebuilds its cubes when the date changes, so the figures are the same on any day you look.

| Setting | Effect |
|---|---|
| `2026-12-11` (default) | the dataset snapshot date, a Friday; the ship day is Monday, December 14 |
| any `YYYY-MM-DD` | that date |
| `today` | the container's current date; cubes are refreshed every night at 00:05 |

Set it before starting (`AS_OF_DATE=2026-12-18 docker compose up -d --wait`, or in a `.env` file), or
while running with `PUT /hrct/api/v1/as-of` and `{"value":"2026-12-18"}`. Expiry is counted in calendar
days: expired at 0 days left or fewer, too close to expiry to ship at 1 to 21, OK at 22 or more.

The weather follows the as-of date. With a fixed date the application replays recorded Open-Meteo values
for 9 to 16 December 2026 (the `weather` container), starting on the evening of the as-of date; for
another fixed date the recording is moved by whole days, and the page says so. With `AS_OF_DATE=today`,
or with `WEATHER_SOURCE=open-meteo` (also `auto`, `nws`), the forecast is live.

## REST API

Base URL `http://localhost:52773/hrct/api/v1`, Basic authentication, JSON in and out; errors look like
`{"error":{"status":400,"message":"..."}}`.

| Method and path | Returns |
|---|---|
| `GET /today` | the first sentence, the ways out it names, and the action list; each line has its amount, what the amount is, and its SCO issue |
| `GET /packing?asOf=` | the store orders due by the next ship day: which can be packed, which part stops the others, the shipments that carry it, who can deliver instead, and the orders that wait |
| `GET /what-if?packs=20`, `?shipment={uid}`, `&part={id}`, `&days=1..5`, `&asOf=` | the waiting orders that ship if 20 more units of the missing part, or those of that shipment, arrive by the next ship day, in the order they are packed and with their value; the orders that would wait instead; what is still missing; for that day and the four ship days after it. `nextShortage`: what runs short next if nothing else arrives, the truck to ask about, and how many other shipments with the part are overdue or promised by then. `part`: another part that orders wait for; without it, the one whose waiting orders are worth the most |
| `POST /actions/{uid}/close` | closes the line's SCO issue with `{"note":"..."}` as the comment |
| `GET /tiles` | the five tiles with exact figures |
| `GET /kpis` | this application's SCO Business KPI values, read through SCO's Analytics API |
| `GET /items/{item}/next-lot?asOf=` | the in-stock lot that expires next among lots that can still ship |
| `GET /suppliers/{id}` | a supplier's call sheet: deliveries against both dates, its overdue shipments that store orders wait for, its truck with the part that runs short next, orders due, a backup for each part, the calls in order, its SCO issue |
| `GET /weather`, `POST /weather/refresh?source=` | the stored forecast; fetch now |
| `GET /health`, `GET /as-of`, `PUT /as-of`, `GET /dataset`, `GET /inventory/expiry`, `GET /python` | application state and the dataset |

```bash
curl -u superuser:SYS http://localhost:52773/hrct/api/v1/packing
```

## IPM

The released version is on the community IPM registry (pm.community.intersystems.com). In the `SC` namespace
of an SCO 2026.1 instance, with IPM installed in `%SYS` and `zpm "enable -community"` run in `SC`:

```
SC> zpm "install holiday-rush-control-tower"
SC> do ##class(HRCT.Setup).AfterStart()
```

`AfterStart` is the work of the container start hook; it calls SCO's REST API, at `http://webgateway` as
`superuser`/`SYS` unless `SCO_REST_BASE`, `SCO_API_USER` and `SCO_API_PASSWORD` say otherwise, so the
predefined passwords must not be expired. It asks the service at `WEATHER_RECORDED_URL` (default
`http://weather:8080`, the `weather` container of this repository) for the recorded weather; when that
service does not answer, it asks Open-Meteo and the US National Weather Service. The install step needs an SCO
instance whose SC_Data holds no other data, and downloads the contest dataset from GitHub. The
`ipm-registry` workflow did exactly this for version 1.3.0 in a fresh SCO container and then ran the
README's checks ([run 49108820358](https://github.com/anu-rich/holiday-rush-control-tower/actions/runs/49108820358));
`ipm-package` checks the package of the current commit on every push to `main`.

`module.xml` makes the application an IPM module (`holiday-rush-control-tower`): the classes in `src/`,
the unit tests in `tests/`, and an install step (`HRCT.Setup.Activate`) that copies `web/`, `python/`,
`kpi/`, `model/`, `runtime/`, `dfi/`, `data/contest/` (the manifest) and `data/capacity/`, creates the web
application, downloads the contest dataset, loads it and the own dataset, and builds the cubes. The
package holds no contest data. The Docker build installs it with `zpm "load"`. On SCO Community Edition
2026.1-1.7.3, IPM must be installed in `%SYS` and enabled in `SC` (installed straight into `SC`, it cannot
load any module). If the IPM registry cannot be reached or `zpm "load"` fails, the build compiles the
sources directly so the application still works, prints a warning that the module is NOT registered with
IPM, and the IPM unit test (and `/health`, field `ipm.registered`) shows it.

## How the application uses SCO

Nothing from the SCO image is copied into or redistributed by this repository: the image is pulled from
the InterSystems Container Registry when you install. The application uses SCO as follows:

- REST APIs: the Analytics API (KPI definitions and values, `kpiissues`, `closeissue`), the Data API
  (creating and reopening issues; suppliers, carriers and products for the Streamlit app), the Data Model
  API (creating the custom object `HumidityReading`, `updatecustomapi`) and IRIS's BI REST API
  (`/api/deepsee/v3`) for the Streamlit app;
- SQL on the tables of SCO's data model (`SC_Data`): the install step loads the contest files and the own
  dataset (into `SC_Data.ProductionCapacity`) with `LOAD DATA`, the application reads the tables, and the
  forecast service writes its hourly readings into `SC_Data.HumidityReading`, the table of the custom
  object created through the Data Model API;
- SCO's task classes: the install step runs `SC.Core.Tasks.BuildCubes` once to build SCO's built-in cubes
  (as SCO's daily task does), and one unit test runs `SC.Tasks.MasterTask` once;
- SCO's production: the start hook adds one business service, "HRCT Humidity Forecast", to
  `SC.Core.BP.SCDefaultProduction` with the Interoperability configuration classes
  (`Ens.Config.Production`, `SaveToClass`, `Ens.Director.UpdateProduction`);
- SCO's built-in cube `SupplyShipmentCube` behind the KPIs `HRCTSupplierLatePct` (dimension
  `actualVsRequestedDelivery`) and `HRCTSupplierLatePromisedPct` (`actualVsCommittedDelivery`), and the
  IRIS BI portal for the dashboard.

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
  [below](#licences-of-what-is-not-ours-in-full).
- Everything else was written for this repository. Nothing from the SCO image is copied into it;
  [the section above](#how-the-application-uses-sco) lists how the application uses SCO.

### Licences of what is not ours, in full

- `python/hrct_dataset.py`, and the schema queries, `LOAD DATA` statement and load diagnostics in
  `src/HRCT/Data/Loader.cls`: adapted (translated from TypeScript) from
  [intersystems-community/sco-workbench](https://github.com/intersystems-community/sco-workbench), commit
  `552b3cc`, files `backend/src/util/sc-data-mapping.ts` and `backend/src/iris/sc-data-load-ops.ts`, MIT
  licence, Copyright (c) 2026 InterSystems Corporation; the licence is in `python/LICENSE-sco-workbench`
  and each file names the parts it adapts.
- `docker/webgateway/CSP.conf` and `CSP.ini`: from
  [intersystems-community/sco-community-setup-example](https://github.com/intersystems-community/sco-community-setup-example),
  commit `6e01194`, MIT licence, Copyright (c) 2026 InterSystems Developer Community; that repository's
  licence is in `docker/webgateway/LICENSE`. The compose layout follows the same example.
- Images: `containers.intersystems.com/intersystems/supplychainorchestrator-community:2026.1-1.7.3` and
  `containers.intersystems.com/intersystems/webgateway:2026.1`, used as published; `python:3.12-slim`
  (Docker Official Image) for the `weather` and `streamlit` containers. IPM 0.10.10 is downloaded from the
  community registry during the build; Streamlit 1.45.1 (Apache 2.0) and the libraries pinned in
  `streamlit/requirements.txt` are installed from PyPI when the `streamlit` image is built. None of them
  is copied into this repository.
