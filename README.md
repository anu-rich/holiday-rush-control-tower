# Holiday Rush Control Tower

23 of the 140 store orders due to ship by Monday cannot be packed, because 50 packs of candy canes are missing.
One call can save Monday: an overdue truck with 440 packs is 55 km away, and with it all 23 orders ship. Control Tower also looks ahead: if nothing else arrives, by Thursday 6 orders wait for gingerbread cookies. Eight trucks with them are promised by then, and an overdue one is 3 km away.

**[Online demo](https://holiday-rush.developer.iris-cloud.app/)** (no login) ·
[Video](https://youtu.be/bODyhFvyi04) (2:31) ·
[Open Exchange](https://openexchange.intersystems.com/package/Holiday-Rush-Control-Tower-3) ·
[Install](#install) · [Bonus table](#bonus-table) ·
[![CI](https://github.com/anu-rich/holiday-rush-control-tower/actions/workflows/ci.yml/badge.svg)](https://github.com/anu-rich/holiday-rush-control-tower/actions/workflows/ci.yml)

![Sam's page: what stops today's orders, what ships if the truck arrives, what runs short next, five figures, and the list for today](https://github.com/anu-rich/holiday-rush-control-tower/raw/main/docs/control-tower.png)

Sam is CrunchCo's warehouse manager. The page runs on InterSystems Supply Chain Orchestrator (SCO); every line of its list is an SCO issue.

**This entry was written by AI coding agents (Claude, Anthropic) working for the repository owner: the code, the tests, the texts, the pictures and the video.** [How it was built](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/BUILD-NOTES.md)

## Sam's Monday in 5 minutes

Use the [online demo](https://holiday-rush.developer.iris-cloud.app/). The data is CrunchCo's snapshot of Friday, December 11, 2026, so the numbers are the same on any day.

1. **Read the first sentence.** "23 of the 140 store orders due to ship by Monday cannot be packed: 50 Candy Canes (12 ct) are missing." Below it are the ways out: the overdue truck from Cocoa Ridge Chocolatiers (440), the next one from Golden Oven Bakery (430, promised for today), and the last resort, 50 from North Pole Confections in 2 days for USD 132: order by Saturday.
2. **Ask "what if".** The page opens on the Cocoa Ridge truck: all 23 waiting orders ship by Monday, USD 1,975. The table looks five ship days ahead: if nothing else arrives, by Thursday 6 orders wait for 15 Gingerbread Cookies. The line beside it says how sure Thursday is: 8 more shipments with 1,520 are promised by then, and an overdue truck with 310, from North Pole Confections, is 3 km away. With that one too the last row reads 0, 0, 0, 0, 0. Type **20** into the field: 10 of the 23 ship, USD 545, and 13 wait. Press **North Pole Confections: 50**: Monday is saved, but by Tuesday 5 orders wait again. The list has the orders in the order they are packed.
3. **Press "call them first".** A Streamlit page opens for Cocoa Ridge: the overdue truck, the supplier's deliveries against both dates, what is due, and the calls in order. The "call them" under the "what if" opens the same page for North Pole Confections.
4. **Press "Close the SCO issue with this note".** Back on Sam's page the call stands under "Handled today". It is the same issue in SCO, and SCO keeps the note as its resolution. Every call is an SCO issue and closes the same way. (In the online demo a closed line opens again after 10 minutes.)
5. **Read the five figures.**
   - Supplier deliveries that kept the promised date: **59.6 %** (994 of 1,667).
   - Stock that expires within 21 days and can no longer ship to stores: **52.6 %** of units (64,569 of 122,783).
   - Store orders due to ship by Monday: **23** of 140 cannot be packed (117 can).
   - Revenue of store orders to date: **USD 361,968**.
   - Damp air: **19** damp hours by Monday evening, 17 of them in a row from Monday, 01:00.
6. **Read "Today", top down**: 82 late store orders to pack, four suppliers to call, soft goods to move away from the dock doors, three lots to ship today. [The full walk-through](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/TOUR.md) has every line.
7. **Press "How this is computed"** under any figure.

## The contest's four tasks

| Task | What Sam gets | See |
|---|---|---|
| 1. Late suppliers | the overdue truck that stops orders, what ships if it arrives, what runs short next and which trucks are due with it, whom to call, who can deliver instead; on-time rate against the promised and the requested date | [`HRCT.Metrics`](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/src/HRCT/Metrics.cls) |
| 2. Expiring stock | which lots to ship first, by which day, and which to pull; an API for the next lot to pick | [REST API](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/REFERENCE.md#rest-api) |
| 3. Damp air | the damp hours of the weekend and the goods at risk; one issue per damp spell | [`HRCT.Weather.Service`](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/src/HRCT/Weather/Service.cls) |
| 4. One screen | this page, and an IRIS BI dashboard that also runs in Streamlit | [Streamlit](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/STREAMLIT.md) |

Two sister entries go deeper, and the page links to their demos: [FEFO Picker](https://github.com/anu-rich/sco-fefo-picker) into expiring stock, [Humidity Guard](https://github.com/anu-rich/sco-humidity-guard) into damp nights.

## Install

You need Docker with Docker Compose v2.1.1 or newer, about 4 GB of free memory, 9 GB of disk, and internet access for the first build.

<!-- ci:install -->
```bash
git clone https://github.com/anu-rich/holiday-rush-control-tower.git
cd holiday-rush-control-tower
docker compose up -d --build --wait
```
<!-- /ci:install -->

The last command returns when everything is ready: about 2 to 3 minutes on a GitHub-hosted runner. Log in as `superuser` with password `SYS` (the Community Edition's default).

<!-- ci:urls -->
| What | Address |
|---|---|
| Sam's page | http://localhost:52773/hrct/ui/ |
| Supplier call (Streamlit, IRIS BI REST API) | http://localhost:8501/ |
| IRIS BI dashboards in Streamlit | http://localhost:8501/dashboards |
| How each number is computed | http://localhost:52773/hrct/ui/how.html |
<!-- /ci:urls -->

CI runs exactly these commands on a clean machine with every push to `main`, asks all [18 addresses](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/INSTALL.md#addresses), and runs the tests:

<!-- ci:test -->
```bash
docker compose exec -T sco iris session IRIS -U SC "##class(HRCT.Setup).RunTests()"
docker compose exec -T streamlit python -m unittest discover -s tests -v
python3 -m unittest discover -s tests/py -v
```
<!-- /ci:test -->

The third command compares the API with [`tests/py/oracle.py`](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/tests/py/oracle.py), a separate program that computes the numbers from the contest's CSV files.

More: [install, tests and troubleshooting](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/INSTALL.md) · [architecture](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/ARCHITECTURE.md) · [reference: REST API, IPM, licences](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/REFERENCE.md)

## Bonus table

The technology bonuses this entry claims, in the Bonus Table template the organizers posted in the
comments to the contest's [technology bonus post](https://community.intersystems.com/post/technology-bonuses-intersystems-programming-contest-holiday-rush-supply-chain): a + in *Added* marks a claimed bonus,
and *Proof* says where to see it.

| Bonus Title | Proof | Added |
|---|---|:---:|
| Build Your Own Dataset | `data/capacity/productionCapacity.csv` in SCO's `ProductionCapacity` object, generated by `tools/generate_capacity.py`; see [Own dataset](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/data/capacity/README.md) | + |
| Business Intelligence Visualization | [`powerbi/`](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/powerbi/README.md): an interactive Power BI report on SCO's data, read through SCO's and this application's REST APIs; [`Control Tower.pbix`](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/powerbi/Control%20Tower.pbix) opens with a double click, the data is inside; see [Power BI report](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/powerbi/README.md) | + |
| Embedded Python | `HRCT.Weather.Forecast.Fetch` (the weather sources), `python/hrct_fetch.py` through `HRCT.Data.Loader.Fetch` (dataset download and SHA-256 check), `python/hrct_dataset.py` (dataset mapping) | + |
| Docker Container Usage | `docker-compose.yml`, `Dockerfile`, `docker/`, `streamlit/Dockerfile`; the commands are in [Install](#install), and [Sam's Monday in 5 minutes](#sams-monday-in-5-minutes) walks through a warehouse task | + |
| IPM Package Deployment | `zpm "install holiday-rush-control-tower"` from the community IPM registry, then `do ##class(HRCT.Setup).AfterStart()`; version 1.3.1 was installed from the registry into a fresh SCO container and checked by the `ipm-registry` workflow ([run 49262963847](https://github.com/anu-rich/holiday-rush-control-tower/actions/runs/49262963847)); see [IPM](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/REFERENCE.md#ipm) | + |
| Online Demo | https://holiday-rush.developer.iris-cloud.app/ on InterSystems Developer Cloud, no login: Sam's page, the supplier call in Streamlit and the IRIS BI dashboard drawn live in Streamlit; closing a line with a note works, and the line opens again by itself after 10 minutes | + |
| Implement an InterSystems Community Idea | [DPI-I-710 Run IRIS BI from Streamlit](https://ideas.intersystems.com/ideas/DPI-I-710): `streamlit/`, http://localhost:8501/; see [Community Idea](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/STREAMLIT.md) | + |
| Find a Bug in Supply Chain Orchestrator | reported for this entry, each with steps to reproduce: first, [sco-bug-reports#39](https://github.com/intersystems-community/sco-bug-reports/issues/39) (one issue KPI on a cube without a listing makes SC_MasterTask fail on every run); second, [sco-bug-reports#46](https://github.com/intersystems-community/sco-bug-reports/issues/46) (an in-transit supply shipment past its committed time stays OnTime in SupplyShipmentCube) | + |
| Complete the Survey | the contest's participant questionnaire, answered for this project on 2026-12-09 | + |
| First Article on Developer Community |  |  |
| Second Article on Developer Community |  |  |
| Video | [demo of Sam's Monday morning on YouTube](https://youtu.be/bODyhFvyi04), 2:31, recorded from the running application | + |

Total: 26 points (Build Your Own Dataset 3, Business Intelligence Visualization 3, Embedded Python 3, Docker Container Usage 2, IPM Package Deployment 2, Online Demo 2, Implement an InterSystems Community Idea 4, Find a Bug in Supply Chain Orchestrator 3, Complete the Survey 1, Video 3).

## Limits and invented data

- **The backup suppliers are invented.** The contest data does not say who else could deliver a part. This entry adds 66 records of spare capacity, lead time and price, made by [`tools/generate_capacity.py`](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/tools/generate_capacity.py) with fixed rules and a seeded random generator. No supplier confirmed anything. "North Pole Confections, 50 in 2 days for USD 132" comes from this file.
- **The rest is the contest's data**, which is fictional too, and the recorded weather of that weekend from Open-Meteo.
- **One date.** Everything is computed for 2026-12-11; another date can be replayed. The five ship days of the "what if" count the stock in the building today and the trucks in the table, and nothing else that arrives or leaves; how many more shipments are promised stands beside it.
- **SCO rounds percentage KPIs up.** The tile says 59.6 % kept the promise; SCO's KPI next to it says 41 % late (673 of 1,667).
- **Streamlit draws pivot-table and KPI widgets only.** Meters, scorecards and maps appear as tables. It only reads IRIS BI, with one account.
- **Not tested on a machine with more than 20 CPU cores**, where the Community Edition's licence may stop IRIS from starting.
- **The video has captions and no voice**, and shows version 1.2.0, without the "what if". A script records it from the running application.
- **Version 1 answered the wrong question.** It ranked lines by money and said "No call needed" for the supplier whose overdue truck carried the missing candy canes. This and what went wrong with SCO is in [the build notes](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/BUILD-NOTES.md).

## License

MIT, see [LICENSE](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/LICENSE). The contest dataset, downloaded at setup, keeps its own MIT licence. Other sources and their licences: [docs/REFERENCE.md](https://github.com/anu-rich/holiday-rush-control-tower/blob/main/docs/REFERENCE.md#data-sources-and-licences).
