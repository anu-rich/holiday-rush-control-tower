# -*- coding: utf-8 -*-
"""The Control Tower's Power BI report: what it must show, computed here from the REST API without Power BI, and the clicks to test.

The same figures are asked from the model inside Power BI Desktop in DAX (QUERIES) and compared in run.py."""
from datetime import date

PROJECT = "Control Tower"
ADDRESS = "https://holiday-rush.developer.iris-cloud.app"
API = "/hrct/api/v1"
KPI = "/api/SC/scbi/v1/kpi/values/"

QUERIES = {
    "totals": """EVALUATE ROW ( "due", [Store orders due], "packable", [Orders that can be packed], "waiting", [Orders that wait], "value waiting", ROUND ( [Value that waits], 2 ),
        "missing", [Units missing], "deliveries", [Deliveries], "late, promised date", [Late against the promise], "late, date asked", [Late against the date asked],
        "kept promise", ROUND ( [Kept the promised date], 6 ), "kept date asked", ROUND ( [Kept the date asked], 6 ), "orders due", [Purchase orders due],
        "value due", ROUND ( [Purchases due, USD], 2 ), "to call", [Suppliers to call], "units on trucks", [Units on trucks], "units due", [Units due],
        "units covered", [Units another supplier covers], "open issues", [Open SCO issues] )""",
    "suppliers": """EVALUATE SUMMARIZECOLUMNS ( Suppliers[Supplier], Suppliers[Call], "delivered", [Deliveries], "late promised", [Late against the promise],
        "late asked", [Late against the date asked], "orders due", [Purchase orders due], "held up", [Store orders held up],
        "sco late promised", SUM ( 'SCO KPI late promised'[Late] ), "sco late asked", SUM ( 'SCO KPI late asked'[Late] ) )""",
    "trucks": """EVALUATE SELECTCOLUMNS ( 'Trucks with the part', 'Trucks with the part'[Truck], "supplier", RELATED ( Suppliers[Supplier] ), "units", 'Trucks with the part'[Units],
        "promised", 'Trucks with the part'[Promised], "overdue", 'Trucks with the part'[Days overdue], "km", 'Trucks with the part'[Km away] )""",
    "waiting orders": """EVALUATE SELECTCOLUMNS ( 'Waiting orders', 'Waiting orders'[Order], 'Waiting orders'[Store], 'Waiting orders'[Ship by],
        "value", ROUND ( 'Waiting orders'[Value], 2 ), "part", RELATED ( 'Missing parts'[Product ID] ) )""",
    "parts due": """EVALUATE SELECTCOLUMNS ( 'Parts due', "supplier", RELATED ( Suppliers[Supplier] ), 'Parts due'[Part due], "units", 'Parts due'[Units],
        'Parts due'[Instead], "covers", 'Parts due'[Covers], "days", 'Parts due'[In days] )""",
    "calls": "EVALUATE SELECTCOLUMNS ( Calls, \"supplier\", RELATED ( Suppliers[Supplier] ), Calls[No.], Calls[What to say] )",
    "today": """EVALUATE SELECTCOLUMNS ( Today, Today[Rank], Today[What to do], "amount", ROUND ( Today[Amount], 2 ), "issue", RELATED ( 'SCO issues'[Status] ) )""",
    "headlines": """EVALUATE ROW ( "today", [Today headline], "suppliers", [Suppliers headline], "supplier", [Supplier headline], "last resort", [Last resort] )""",
}


def call_sheets(api):
    sheets, number = [], 1
    while True:
        try:
            s = api(f"{API}/suppliers/SUP-{number:04d}")
        except Exception:           # the first number the server does not know
            s = None
        if s is None:
            return sheets
        sheets.append(s)
        number += 1


def requests(api):
    """what Power BI asks for (record.py saves the answers for a machine without Docker)"""
    call_sheets(api)
    return [API + p for p in ("/as-of", "/packing", "/today", "/suppliers")] \
        + [f"/api/SC/scdata/v1/issues?pageSize=1000&pageIndex={i}" for i in (0, 1)] \
        + [f"{KPI}{k}?expandDimension=supplier" for k in ("HRCTSupplierLatePromisedPct", "HRCTSupplierLatePct")]


def expected(api):
    """api(path) -> decoded JSON of one GET request; returns {query: rows as Power BI must answer them} and the facts for the story"""
    packing, today, sheets = api(API + "/packing"), api(API + "/today"), call_sheets(api)
    issues = {i["uid"]: i for i in api("/api/SC/scdata/v1/issues?pageSize=1000")}
    sco = {k: {v["label"]: v["details"] for v in api(f"{KPI}{k}?expandDimension=supplier")["values"]} for k in ("HRCTSupplierLatePromisedPct", "HRCTSupplierLatePct")}
    total = {k: api(KPI + k)["values"][0]["details"] for k in sco}
    s = [x["supplier"] for x in sheets]
    delivered, promised, asked = (sum(x[k] for x in s) for k in ("delivered", "latePromised", "late"))
    # two figures SCO computes itself must agree with the application's
    assert total["HRCTSupplierLatePromisedPct"] == {"rawValue": promised, "baseValue": delivered}, "SCO's KPI HRCTSupplierLatePromisedPct and the API differ"
    assert total["HRCTSupplierLatePct"] == {"rawValue": asked, "baseValue": delivered}, "SCO's KPI HRCTSupplierLatePct and the API differ"

    parts = packing["parts"]
    ships = [x for p in parts for x in p["shipments"]]
    waiting = packing["blockedOrders"]
    due = [(x["name"], i) for x in s for i in x["items"]]
    calls = [x for x in sheets if x["decision"]["call"]]
    day = packing["shipDayName"]

    def instead(p):
        """who can step in for the trucks with this part: in time, too late for the ship day, or nobody"""
        b, part = p["backup"], p["name"].split(" (")[0]
        if not b:
            return f"nobody else can deliver {part}"
        if not b["inTime"]:
            d = date.fromisoformat(b["arrives"])
            return f"{b['name']} can deliver {b['covers']:,} {part}, but only on {d:%a}, {d.day} {d:%b}"
        return f"order {b['covers']:,} {part} from {b['name']} by {b['orderByName']}, USD {b['cost']:,.2f}"
    resort = f"If no truck will be here by {day}: {'; '.join(map(instead, parts))}." if parts else "No part is missing."
    cannot = (f"{packing['blocked']} of {packing['due']} store orders cannot be packed: " + ", ".join(f"{p['missing']} {p['name']}" for p in parts) + " missing"
              if waiting else f"All {packing['due']} store orders can be packed")
    want = {
        "totals": [[packing["due"], packing["packable"], packing["blocked"] or None, round(sum(o["value"] for o in waiting), 2) or None, sum(p["missing"] for p in parts),
                    delivered, promised, asked, round(1 - promised / delivered, 6), round(1 - asked / delivered, 6), sum(x["dueOrders"] for x in s),
                    round(sum(x["dueValue"] for x in s), 2), len(calls), sum(x["units"] for x in ships) or None, sum(i["units"] for _, i in due) or None,
                    sum(i["backup"]["covers"] for _, i in due if i["backup"]) or None, sum(i["status"] == "open" for i in issues.values()) or None]],
        "suppliers": [[x["supplier"]["name"], "Call today" if x["decision"]["call"] else "No call needed", x["supplier"]["delivered"], x["supplier"]["latePromised"],
                       x["supplier"]["late"], x["supplier"]["dueOrders"], x["supplier"]["blockedOrders"], sco["HRCTSupplierLatePromisedPct"][x["supplier"]["name"]]["rawValue"],
                       sco["HRCTSupplierLatePct"][x["supplier"]["name"]]["rawValue"]] for x in sheets],
        "trucks": [[x["short"], x["supplierName"], x["units"], x["promised"], x["daysOverdue"], x["km"]] for x in ships],
        "waiting orders": [[o["orderId"][:8], o["customer"], o["committedShipDate"], round(o["value"], 2), o["parts"][0]] for o in waiting],
        "parts due": [[k, i["name"], i["units"], i["backup"]["name"] if i["backup"] else "nobody in time", i["backup"]["covers"] if i["backup"] else 0,
                       i["backup"]["leadTimeDays"] if i["backup"] else None] for k, i in due],
        "calls": [[x["supplier"]["name"], k + 1, t] for x in sheets for k, t in enumerate(x["decision"]["steps"])],
        "today": [[l["rank"], l["title"], round(l["money"], 2), issues[l["issue"]["uid"]]["status"] if l["issue"] else None] for l in today["lines"]],
        "headlines": [[cannot, f"Call {len(calls)} of {len(sheets)} suppliers today" if calls else "No supplier needs a call today",
                       "Choose a supplier to see its call sheet", resort]],
    }
    first = ships[0] if ships else None     # the overdue truck that stands at the top of the list
    sheet = next((x for x in sheets if first and x["supplier"]["name"] == first["supplierName"]), None)
    stores = {}
    for o in waiting:
        stores[o["customer"]] = stores.get(o["customer"], 0) + 1
    latest = max(s, key=lambda x: x["late"] / x["delivered"])
    facts = {"headlines": want["headlines"][0], "still to ship": f"USD {sum(o['value'] for o in waiting):,.2f} still to ship, in {len(stores)} stores", "latest bar": latest["late"] / latest["delivered"], "store": max(stores.items(), key=lambda x: x[1], default=None),
             "latest": [latest["name"], f"{100 * (1 - latest['late'] / latest['delivered']):.1f}%"]}
    facts["decisions"] = {x["supplier"]["name"]: x["decision"]["headline"] if x["decision"]["call"] else x["supplier"]["name"] + ": no call needed" for x in sheets}
    second = next((x for x in sheets if x["supplier"]["nextShortage"]), None)     # its truck brings the part that runs short next
    if second:
        facts["second"] = [second["supplier"]["name"], second["decision"]["headline"], second["decision"]["steps"][0], f"{second['supplier']['nextShortage']['orders']} by {second['supplier']['nextShortage']['shipDayName']}, if nothing else arrives"]
    if sheet:
        facts.update({"supplier": first["supplierName"], "decision": sheet["decision"]["headline"], "step": sheet["decision"]["steps"][0],
                      "kept": f"{100 * (1 - sheet['supplier']['latePromised'] / sheet['supplier']['delivered']):.1f}%"})
    return want, facts


def story(d, facts):
    """clicks through the report like Sam, takes the pictures, and checks that the pages follow the clicks; returns what did not"""
    problems = []

    def see(where, *texts):
        missing = d.shows(*texts)
        print(("ok    " if not missing else "FAIL  ") + where + ": " + (" | ".join(texts) if not missing else f"missing {missing}"))
        problems.extend(missing)

    d.page("Today")
    see("Today", facts["headlines"][0], facts["headlines"][3], *([facts["still to ship"]] if facts["store"] else []))
    d.canvas_picture("1-today")
    d.window_picture("window")
    if facts["store"]:
        store, n = facts["store"]
        d.bar("Orders that wait, by store").click()
        d.settle()
        see("click on a store", f"{store}: {n} order{'s wait' if n > 1 else ' waits'} for a missing part")
        d.canvas_picture("1-today-one-store")
        d.bar("Orders that wait, by store").click()            # the same bar again: back to all stores
        d.settle()
    if "supplier" in facts:
        d.cell("Which truck brings the missing part?", facts["supplier"]).click()
        d.settle()
        d.press_button("Open the call sheet of this supplier")
        see("button to the call sheet", facts["decision"], facts["step"], facts["kept"])
        d.canvas_picture("3-supplier")
    d.page("Suppliers")
    see("Suppliers", facts["headlines"][1])
    d.canvas_picture("2-suppliers")
    d.drill(d.bar("How late is each supplier?", facts["latest bar"]), "Supplier")
    see("drill through to " + facts["latest"][0], facts["latest"][0], facts["latest"][1])
    d.press_button("Show all suppliers")             # after a drill-through the selector offers only the one item until this button is pressed
    other = d.choose(facts["latest"][0])
    see("the selector after 'Show all suppliers'", facts["decisions"].get(other, f"another supplier than {facts['latest'][0]}"))
    if "second" in facts:
        if other != facts["second"][0]:
            d.choose(this=other)                     # the selector takes several suppliers: the same one again leaves it out
            d.choose(this=facts["second"][0])
        see("the call sheet of the truck with the part that runs short next", *facts["second"][1:])
        d.canvas_picture("3-supplier-next-part")
    d.page("Today")
    return problems
