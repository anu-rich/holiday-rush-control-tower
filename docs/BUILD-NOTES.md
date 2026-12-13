# How this was built

This entry was written by AI coding agents (Claude, Anthropic) working for the repository owner, who agreed to enter it in the contest and to publish it. Because an AI wrote it, nothing here should be taken on trust: the figures on the page are recomputed in CI from the raw CSV files by a separate program, and the install runs from the README on a clean machine with every push to `main`.

## What went wrong and how it was solved

- **The first version answered the wrong question.** It ranked lines by money and said "No call needed" for the supplier
  whose overdue truck carried the missing candy canes. Version 1.2 computes which orders can be packed and starts the list there.
- **The truck does not save the week.** The first plan for the "what if" took it for granted that the 440 candy canes of the
  overdue truck settle everything. Packing the orders again for the next five ship days showed the shortage behind the first
  one: all 23 orders ship by Monday, and by Thursday 6 wait for Gingerbread Cookies. Version 1.3 says both and names the
  second truck, overdue and 3 km away. With both, no order due by Friday waits.
- **The link to that second truck led to "No call needed".** Its supplier is on time with 94 % of its deliveries, so its call
  sheet, SCO and Power BI knew no reason to call: the mistake of the first version again. The rule got a third reason, the
  truck with the part that runs short next, in the one method that all of them read; the second call is now a line and an SCO
  issue like the first.
- **SCO raises an issue KPI's issue only once per record.** Once it is closed, the record never gets a new one, even when the
  condition comes back. The application raises a follow-up issue of the same shape through SCO's Data API, and SCO's task then
  keeps it open or closes it like its own.
- **One broken issue KPI stops SCO's issue task for every KPI** ([sco-bug-reports#39](https://github.com/intersystems-community/sco-bug-reports/issues/39)).
  Every cube behind an issue KPI has a listing, the definitions are checked before they are deployed, and CI runs
  `SC.Tasks.MasterTask` once and fails on any error.
- **`zpm "load"` runs the install step in a transaction, and SCO's per-minute task can lock the cubes over uncommitted rows.**
  The build of SCO's own cubes moved to a step after the commit.
- **SCO rounds percentage KPIs up to a whole percent.** The page shows the exact figures from its own API and the KPI value next to them.
