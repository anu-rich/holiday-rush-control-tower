# Install, addresses, tests, troubleshooting

The three commands are in the [README](../README.md#install). IPM is in the [reference](REFERENCE.md#ipm).

## What the install needs and does

Docker Desktop (Windows, macOS) or Docker Engine 24+ with Docker Compose v2.1.1+ (the first
version with `up --wait`), about 4 GB of free memory and 9 GB of disk, and internet access for the
first build: the SCO image (1.6 GB) comes from the InterSystems Container Registry without a login, the
Python base image and Streamlit's packages from Docker Hub and PyPI, and the contest dataset (4.6 MB)
from GitHub. No step needs `sudo` beyond what Docker itself needs. Python 3.9+ only to run the API tests.

`docker compose up -d --build --wait` returns when everything is ready: about 2 to 3 minutes on a GitHub-hosted
runner, measured in this repository's CI. On a slower connection the first pull of the SCO image takes longer;
later starts take well under a minute. The build downloads the contest dataset (17 files, 30,938 rows)
from the contest's setup repository at a pinned commit, checks the SHA-256 of each file, loads it with
this application's own dataset into SCO's data model, and builds the cubes. `docker compose down` stops
everything; the next `up` starts fresh.

Four containers run: `sco` (SCO with this application), `webgateway` (the web server), `weather` (replays
the recorded weather of the snapshot weekend) and `streamlit` (the supplier call and the IRIS BI
dashboards, on this computer only).

## Addresses

Log in as `superuser` with password `SYS` (the Community Edition's default); the browser asks once.
The Streamlit pages need no login: the app signs in to IRIS itself and listens on 127.0.0.1 only.
CI asks every address of this table with every push to `main`.

<!-- ci:urls -->
| What | Address |
|---|---|
| Sam's page | http://localhost:52773/hrct/ui/ |
| Supplier call (Streamlit, IRIS BI REST API) | http://localhost:8501/ |
| IRIS BI dashboards in Streamlit | http://localhost:8501/dashboards |
| How each number is computed | http://localhost:52773/hrct/ui/how.html |
| Today list (REST) | http://localhost:52773/hrct/api/v1/today |
| Which store orders can be packed (REST) | http://localhost:52773/hrct/api/v1/packing |
| What ships if 20 more packs arrive (REST) | http://localhost:52773/hrct/api/v1/what-if?packs=20 |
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

## Run the tests

The three commands are in the [README](../README.md#install).

- The first runs the ObjectScript unit tests inside the `sco` container: the figures for
  2026-12-11, the cubes against SQL, the KPIs through SCO's API, the weather pipeline, and one
  `SC.Tasks.MasterTask` run that must finish without an error.
- The second runs the Streamlit pages headless inside the `streamlit` container.
- The third runs the Python tests: they call the REST API, SCO's APIs and
  the IRIS BI REST API through the web server and compare the answers with `tests/py/oracle.py`, which
  computes the numbers from the CSV files directly (it downloads them the first time, checking the same
  SHA-256); they also close a line and change the as-of date. `BASE_URL`, `STREAMLIT_URL`, `IRIS_USER` and
  `IRIS_PASSWORD` point them elsewhere.

CI follows the README on a clean machine with every push to `main`: it installs with the three commands, asks every
address above, and runs these tests.

## Demo video

https://youtu.be/cBHB-YEzNI0 (3:06) shows version 1.3.1. `.github/workflows/video.yml` (started from the
Actions tab) installs as the README says on a fresh GitHub-hosted runner and records Sam's Monday morning in the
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
