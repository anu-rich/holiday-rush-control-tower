# Run IRIS BI from Streamlit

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

![The HRCT/Control Tower dashboard drawn in Streamlit from its IRIS BI definition](streamlit-dashboard.png)

**Not covered.** Widgets fed by anything other than a pivot table or a KPI, and widgets without a data
source, are named on the page but not drawn; meters, scorecards and maps appear as tables; controls other
than "apply filter" are skipped; the app only reads IRIS BI; it signs in with one account from
`docker-compose.yml` rather than each user's. Behaviours of this IRIS version that the client handles:
`Data/PivotExecute` ignores `FILTERS`, so a filtered widget runs its pivot's MDX through
`Data/MDXExecute`; errors come back as HTTP 200 with `Info.Error`.
