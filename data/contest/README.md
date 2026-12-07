# CrunchCo contest dataset (downloaded at setup)

The "Holiday Rush" contest dataset is not stored in this repository. The install step downloads its
17 CSV files from the contest's setup repository,
[isc-chlangle/sc-developer-contest-setup](https://github.com/isc-chlangle/sc-developer-contest-setup),
folder `dataset/`, at the commit pinned in [dataset.json](dataset.json)
(`90f15b90705043aab2cd79092db925acc3604a62`), checks the SHA-256 of each file against the same list,
and loads them into SCO's data model. A file that cannot be downloaded, or that has another SHA-256,
stops the install with a message that says which file and what to do.

The data is a snapshot of CrunchCo Distribution as of Friday 2026-12-11, covering 2026-11-20 to
2027-01-31: 17 files, 30,938 data rows. It is distributed under that repository's MIT licence
(Copyright (c) 2026 InterSystems Corporation):
<https://github.com/isc-chlangle/sc-developer-contest-setup/blob/90f15b90705043aab2cd79092db925acc3604a62/LICENSE>.

Without access to GitHub, download the 17 files of `dataset/` at that commit by other means and put
them into this folder before building: files with the expected SHA-256 are used as they are.

The application maps the friendly headers onto SCO's SC_Data columns when it loads them (see
`python/hrct_dataset.py`); two columns have no place in the SCO data model and are not loaded:
`products.csv` ImageUrl and `salesOrders.csv` Type.
