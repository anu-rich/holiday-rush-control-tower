# Sam's Monday, line by line

The long version of [Sam's Monday in 5 minutes](../README.md#sams-monday-in-5-minutes), in the
[online demo](https://holiday-rush.developer.iris-cloud.app/) (no login) or in your own installation
(http://localhost:52773/hrct/ui/).

The data is CrunchCo's snapshot of Friday, December 11, 2026. Everything below is computed for that date,
orders are packed for the next working day, Monday, December 14, and the weather is the recorded weather
of that weekend (see [the as-of date](REFERENCE.md#the-as-of-date) for other dates and live weather).

1. **Read the first sentence.** "23 of the 140 store orders due to ship by Monday cannot be packed: 50
   Candy Canes (12 ct) are missing." Below it, the ways out in order: shipment `d9882c88` from Cocoa Ridge
   Chocolatiers carries 440 and was promised for Dec 9, call them first; shipment `a4d7b9fc` from Golden
   Oven Bakery carries 430 and is promised for today (carrier's ETA Dec 13); the last resort, if neither
   will be here by Monday, is North Pole Confections, 50 in 2 days for USD 132: order by Saturday.
2. **Ask "what if".** The field below counts what each way out gives, for the next five ship days. The orders are
   packed again by the same rules, from the stock in the building today; nothing else arrives and nothing leaves.

   | Candy canes that arrive | Orders that ship by Monday | Orders waiting by Mon 14, Tue 15, Wed 16, Thu 17, Fri 18 |
   |---|---|---|
   | none | none of the 23 | 23, 28, 32, 45, 51 |
   | 20 | 10 of the 23, USD 545 | 13, 18, 22, 35, 41 |
   | 50, North Pole Confections | all 23, USD 1,975 | 0, 5, 9, 22, 28 |
   | 440, the Cocoa Ridge truck | all 23, USD 1,975 | 0, 0, 0, 6, 12 |
   | 440, and the truck with 310 Gingerbread Cookies | all 23, USD 1,975 | 0, 0, 0, 0, 0 |

   Buying 50 saves Monday only. The Cocoa Ridge truck is enough until Wednesday; then the next part runs short: if nothing
   else arrives, by Thursday 6 orders wait for 15 Gingerbread Cookies. The page says how sure Thursday is: 8 more shipments
   with 1,520 of them are promised by then. Any one of the 8 alone gives the five zeros of the last row, and by their
   suppliers' own record the 5 that are promised by Dec 14 come in time in 91 to 97 % of cases. One more is overdue and
   only 3 km away: shipment `c7ebaac4` from North Pole Confections with 310. A call to them makes sure.

   Orders are packed oldest first, so a few packs can also push an order back: with 10 packs, 5 orders ship and 1 that
   could ship before now waits. The page says so and lists it.
3. **Five figures** answer "how are we doing?":
   - supplier deliveries that kept the promised date: **59.6 %** (994 of 1,667). Against the date CrunchCo
     asked for it is 82.8 %, and there two suppliers stand out: Prairie Crunch Snacks (40.4 % late) and
     Golden Oven Bakery (36.3 %). All six miss their own promise about equally often (33 to 44 % of
     deliveries), so the promise does not tell them apart; the date asked does;
   - stock that expires within 21 days and can no longer ship to stores: **52.6 %** of units (64,569 of
     122,783), plus 5,091 units already expired;
   - store orders due to ship by Monday: **23** of 140 cannot be packed (117 can);
   - revenue of store orders to date: **USD 361,968** by basket; Fireside Snack Box is above its plan;
   - damp air: **19** damp hours (85 % relative humidity or more) by Monday evening, 17 of them in a row from Monday, 01:00.
4. **Read "Today", top down.** The list starts with what stops today's baskets; every amount says what it is:
   1. **23 store orders wait for 50 Candy Canes** (USD 1,975 of baskets still to ship). All ten trucks
      that carry them are looked at. Named: the overdue one (Cocoa Ridge, 440, promised for Dec 9, 55 km
      away, call them first) and the next one (Golden Oven, 430, promised for today, carrier's ETA Dec 13,
      98 km away); four more are promised by Monday. Last resort, if neither will be here by Monday: North
      Pole Confections, 50 in 2 days for USD 132; order by Saturday.
   2. **Pack the 82 late store orders today; chase 87 that are on trucks**: stock covers all 82; the
      87 are with UPS (36), DHL (26) and FedEx (25), 70 past the carrier's ETA.
   3. **Call Cocoa Ridge Chocolatiers**, about that truck. Its record is good (10.5 % late); the call is
      for the candy canes. It stops the next ship day, so it comes first; the other calls follow by amount.
   4. Call Golden Oven Bakery, and ask about its truck with the candy canes too: 106 of 292 deliveries
      late (36.3 %), 18 purchase orders due Dec 12-18 (USD 56,785). If they cannot confirm: North Pole
      Confections can cover 3,220 units, Ribbon & Box Packaging 3,110.
   5. Call Prairie Crunch Snacks: 108 of 267 late (40.4 %), 17 orders due (USD 54,180).
   6. Call North Pole Confections (USD 36,543), to make sure of Thursday: its shipment `c7ebaac4` with 310
      Gingerbread Cookies is 3 days overdue and 3 km away. Its record is good (5.6 % late).
   7. Damp air for 19 h, 17 of them in a row from Monday 01:00: move cookies, candy and snacks away from
      the dock doors.
   8. Ship 3 lots today and 2 more by Tuesday; pull 8 expired lots. The three (USD 19,701) have their last
      day today: on Monday no store takes them. USD 369,162 of stock can no longer go to stores: expired,
      or too close to expiry.
   9. Raise the demand plan for Fireside Snack Box: 63 units are booked for the next 28 days, the plan has 42.
5. **Decide whom to call.** "Call them first" in the first lines, and "Open the supplier call" on line 1, open the
   Streamlit page for Cocoa Ridge (http://localhost:8501/?supplier=SUP-0003); "call them" under the "what if" opens it
   for North Pole Confections, whose truck brings the part that runs short next. From IRIS BI, through its REST API: the
   deliveries by arrival day, the orders due by part, and who can cover each part (spare capacity, lead time, price,
   late share). The overdue shipment and the calls in order, with each backup's record against both
   dates, come from the application's own API. The page for Golden Oven Bakery shows its truck the same way.

   ![The supplier call in Streamlit](streamlit-supplier-call.png)
6. **Act and close.** Sam writes what was agreed in the note box and closes the SCO issue with it. SCO
   keeps the note as the issue's resolution; the line moves to "Handled today". Each call has its own
   issue. (In the online demo a closed line opens again after 10 minutes.)
7. **Check a number, go deeper.** Each figure and line links to [how it is computed](../web/how.html); each
   tile shows an SCO Business KPI on the same data, for example `HRCTSupplierLatePromisedPct` = 41 % (673
   of 1,667; SCO rounds percentages up). The IRIS BI dashboard breaks the cubes down by supplier, product,
   store and carrier, in the IRIS BI portal or drawn in Streamlit at http://localhost:8501/dashboards.
   A picker's handheld asks the REST API which lot to take: `GET /hrct/api/v1/items/PART003/next-lot`
   answers lot `111f92ef…`, 31 days left; expired lots and lots within 21 days of expiry are skipped.

## Two sister entries

[FEFO Picker](https://github.com/anu-rich/sco-fefo-picker) goes deep into expiring stock, from the shelf to the
truck at the dock; [Humidity Guard](https://github.com/anu-rich/sco-humidity-guard) into damp nights. Lines 8 and 7 of
the list link to their online demos. Each installs on its own; they use the same port and an empty SCO instance, so
run one at a time.
