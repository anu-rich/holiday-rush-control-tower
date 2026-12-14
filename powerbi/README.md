# Power BI report

An interactive Power BI report on the data of InterSystems Supply Chain Orchestrator (SCO): see which store orders cannot
be packed and which trucks can bring the missing part; choose a supplier, see how often it was late, its overdue truck and the store
orders that wait for it, and decide whom to call.

![Today: 23 of 140 store orders cannot be packed, the trucks that bring the missing part, and the list for today with its SCO issues](docs/1-today.png)

## Open it

1. Install [Power BI Desktop](https://www.microsoft.com/en-us/download/details.aspx?id=58494): free, Windows, November 2026 or later.
2. Open [`Control Tower.pbix`](Control%20Tower.pbix) with a double click. The data is in the file: no login, no SCO needed.
3. *Home > Refresh > Data* reads the [online demo](https://holiday-rush.developer.iris-cloud.app/) again. The first time, Power BI asks
   how to connect: choose *Anonymous*, then *Connect*. If that first refresh ends with an error, refresh once more. The report needs version 1.2.0 of the application or newer.

**Your own installation** (the three commands of the main README): press the arrow under *Home > Transform data*, choose *Edit
parameters*, set `SCO address` to `http://localhost:52773`, `SCO user` to `superuser` and `SCO password` to `SYS`, press *OK*, then
*Apply changes*. The parameters are plain text in the file, so do not save it with a password that matters.

`Control Tower.pbip` is the same report as text, without data: the model in `Control Tower.SemanticModel` (TMDL), the pages in
`Control Tower.Report` (PBIR). Open it and press *Refresh now*.

## What it shows

| Page | Sam's question | What to click |
|---|---|---|
| **Today** | Which store orders cannot be packed, and which truck brings the missing part? | a store: its orders; a truck, then the button at the top right: the call sheet of its supplier |
| **Suppliers** | Who is late, and whom do I call? | a supplier, then the button; or the filter *Call* |
| **Supplier** | What do I say, in which order, and who can deliver instead? | choose a supplier at the top right |

While editing, Power BI follows a button with Ctrl + click. *Supplier* is a drill-through page: a right click on a supplier in any
chart or table, then *Drill through*, opens it too. There, *Show all suppliers* gives you the whole list back, to choose another one.

| How late is each supplier? | The call sheet of one supplier |
|:---:|:---:|
| ![Suppliers: late against their own promise and against the date asked for, purchases due, whom to call and why](docs/2-suppliers.png) | ![Call Cocoa Ridge Chocolatiers today: the calls in order, the parts due and who can deliver them instead](docs/3-supplier.png) |

## Where the data comes from

| Tables in Power BI | Read from |
|---|---|
| SCO issues | SCO's Data API, `/api/SC/scdata/v1/issues` |
| SCO KPI late promised, SCO KPI late asked | SCO's Analytics API, `/api/SC/scbi/v1/kpi/values/HRCTSupplierLatePromisedPct` and `HRCTSupplierLatePct`, by supplier |
| Packing, Waiting orders, Missing parts, Trucks with the part | SCO's sales orders, recipes, stock and supply shipments, `/hrct/api/v1/packing` |
| Suppliers, Calls, Parts due | the call sheets over SCO's shipments and purchase orders, `/hrct/api/v1/suppliers/{id}` |
| Today | the list of Sam's page, `/hrct/api/v1/today`: every line is an SCO issue |

The line at the bottom of every page compares the late deliveries in the report with SCO's own Business KPI. Who can deliver instead,
in how many days and at what price comes from this entry's own, made-up dataset of spare capacity; the rest is the contest's data.

## How it was checked

The workflow [`powerbi`](../.github/workflows/powerbi.yml) installs the application as the README says, installs Power BI Desktop from
Microsoft on a Windows machine, opens the project, refreshes it and saves the `.pbix`. It opens that file again and then

- asks the model in DAX for 835 figures and compares them with figures computed from the REST API without Power BI
  ([`report.py`](../.github/powerbi/report.py)): totals, every supplier, every waiting order, every truck, part and call;
- clicks like Sam: one store, the overdue truck, the button to the call sheet, the drill-through to the latest supplier, the call
  sheet of the supplier whose truck has the part that runs short next, and reads what the pages then say;
- takes the pictures above.

The Windows machine cannot run the Linux containers, so it gets the recorded answers of the installation at `http://localhost:52773`,
behind the same login; when the online demo runs the same version, the report is refreshed from the demo too. The line at the bottom
of each page says where the data in the file came from.

The report was written as text by an AI coding agent (Claude, Anthropic), like the rest of this repository.
