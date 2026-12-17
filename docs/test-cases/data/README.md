# Test data (Liquibase)

Twenty-nine consignments (six for the documented cases, eight more for manual plate lookups, fifteen for dangerous goods, customs, cabotage and multi-trailer loads) that the data-dependent cases in [../xroad-provide.md](../xroad-provide.md) and
[../admin-api.md](../admin-api.md) rely on. They are a Liquibase changeset, so an administrator loads
them with the migration tool already used for the schema; nothing else to run.

| datasetId | Main transport means | Mode | Registration | Route | Equipment |
|---|---|---|---|---|---|
| `11111111-0000-4000-8000-000000000001` | `TST-001` | road (3) | EE | EE → LV, dangerous goods `1` | — |
| `11111111-0000-4000-8000-000000000002` | `TST-002` | road (3) | DE | DE → EE | used `CONT-100` |
| `11111111-0000-4000-8000-000000000003` | `IMO9321483` | sea (1) | FI | FI → EE | carried `CONT-200`, `CONT-201` |
| `11111111-0000-4000-8000-000000000004` | `OH-LKA` | air (4) | FI | SE → EE | — |
| `11111111-0000-4000-8000-000000000005` | `TST-001` (second trip, same vehicle) | road (3) | EE | EE → FI | — |
| `11111111-0000-4000-8000-000000000006` | `WAGON-77` | rail (2) | LV | LV → EE | — |

Second changeset `test-consignments-2`: plates for hand-run lookups. The truck is the main transport
means, the trailer is *used equipment* (category `T10`, registration `EE`), so a lookup by either plate
finds the consignment. Plates are upper case. Containers are carried equipment (`BPR`, valid ISO 6346 ids).

| datasetId | Truck | Trailer(s) | Route | Dangerous goods | Carried containers |
|---|---|---|---|---|---|
| `…0007` | `888UUU` | `735DF` (O2) | EE → LV | `1` explosives | — |
| `…0008` | `031AVH` | `300DK` (O2) | EE → FI | — | `MSKU1234565`, `TGHU7654320` |
| `…0009` | `963APY` | `060TP` (O4) | DE → EE | `3` flammable liquids | — |
| `…0010` | `244AEH` | `337YLN` (light) | EE → LT | — | — |
| `…0011` | `587AXF` | `055YHY` (O4) | EE → PL | — | `MAEU4567896`, `CMAU2345670`, `HLCU9876543` |
| `…0012` | `587AXF` (same truck, other trip) | `611YHZ` (O4 tipper) | EE → EE | — | — |
| `…0013` | `031AVH` (second trip) | `793YKT` (O3) | LV → EE | `8` corrosives | — |
| `…0014` | `557SCG` (bus) | `442DC` (light) | EE → LV | — | — |

Third changeset `test-consignments-3` (`…0015`–`…0029`), the same plates in new combinations. Road rows are
accepted 2026-12-27..2027-01-04, so the expiry job leaves them until 2027-01-10 (the earliest row; the last ones expire 2027-01-18). Trailer registration
countries are stored per trailer (`used_equipment_countries`).

| datasetId | Truck | Trailer(s) | Route | Dangerous goods | Case |
|---|---|---|---|---|---|
| `…0015` | `888UUU` | `735DF` | EE → LT | `2` gases | dangerous goods |
| `…0016` | `963APY` | `060TP` | EE → FI | `6` toxic | dangerous goods |
| `…0017` | `244AEH` | `793YKT` | LT → EE | `9` miscellaneous | dangerous goods |
| `…0018` | `031AVH` | `300DK` | EE → UA | — | customs: export outside the EU |
| `…0019` | `587AXF` | `055YHY` | TR → EE | — | customs: import from outside the EU |
| `…0020` | `587AXF` | `611YHZ` (tipper) | GB → EE | `3` flammable liquids | customs and dangerous goods |
| `…0021` | `244AEH` | `337YLN` | EE → LV | — | international trip, unloaded 2026-12-28 |
| `…0022` | `244AEH` | `337YLN` | LV → LV | — | cabotage 1 (2026-12-29) |
| `…0023` | `244AEH` | `337YLN` | LV → LV | — | cabotage 2 (2026-12-30) |
| `…0024` | `244AEH` | `337YLN` | LV → LV | — | cabotage 3 (2027-01-01), the last one allowed |
| `…0025` | `244AEH` | `337YLN` | LV → LV | — | cabotage 4 (2027-01-03), over the limit of three in seven days |
| `…0026` | `963APY` | `060TP` | EE → FI | — | international trip |
| `…0027` | `963APY` | `060TP` | FI → FI | `3` | cabotage in another country, with dangerous goods |
| `…0028` | `587AXF` | `055YHY` (EE), `060TP` (LV) | EE → DE | — | two trailers, containers four containers |
| `…0029` | `963APY` | `735DF` (EE), `300DK` (LT), `337YLN` (PL) | LV → NL | — | three trailers from three countries, three containers |

The table has no customs column, so a customs consignment is one whose acceptance/loading or
delivery/unloading country is outside the EU (`UA`, `TR`, `GB`). Cabotage is a road consignment whose
loading and unloading country are equal and differ from the truck's registration country (`EE`); search
it with `loadingCountry` and `unloadingCountry` criteria, a lookup by plate shows the whole sequence.
The container ids are generated with valid ISO 6346 check digits (see the SQL). Expected answers for these
rows are **derived** from the columns, not yet written into `xroad-provide.md`.

Road rows are accepted 2026-11-05..09, so the expiry job leaves them until about 2026-11-19.

All rows: gate `EU-EE`, platform `mock`, status `ACTIVE`.

## Air consignments (`…0030`–`…0034`)

Loaded by `changelog/20261217-load-air-consignments.sql` (`context:dev,prelive,test`). The full FTI010 datasets
are hand-written in [`air/`](air/) (`air-1`…`air-5` = `…0030`…`…0034`); the mock platform and the developer
mock serve those files verbatim. After editing one run `python3 scripts/sync-mock-datasets.py`; the search
columns in the database do not follow, a change to them needs a further changeset.

| datasetId | Aircraft | Flight | Route | Dangerous goods column | Contents |
|---|---|---|---|---|---|
| `…0030` | `D-ABTL` | LH760 | TLL → FRA | `3` (also 6.1, 4.3) | four dangerous goods packages |
| `…0031` | `OH-LWA` | AY073 | HEL → HND | `0` | medicines 2–8 °C |
| `…0032` | `D-ALEI` | QY1972 | LEJ → TLL | `9` | parcels with lithium batteries |
| `…0033` | `YL-CSL` | BT311 | RIX → TLL | `6` (also 9) | lab samples and dry ice |
| `…0034` | `D-ALFA` | LH8401 | ORD → FRA, then road to Jüri | `8` | machine parts and a corrosive liquid |

Each row holds one dangerous goods class (the first one in the dataset, whole-number part), so a search by
another class of the same consignment does not find it. Find one with `transport-means`
`{"identifier":"D-ABTL","scope":"local"}`.

## Finding each dataset

`UIL` of every row is `{"gateId":"EU-EE","platformId":"mock","datasetId":"<id above>"}`. Calls are the
X-Road ones from [../xroad-provide.md](../xroad-provide.md) (`$BASE`, `X-Road-Client` of a holder of
`EU02` such as `EE/GOV/70000093/ants`, a fresh `X-Road-Id`).

| datasetId | `POST /provide/v1/transport-means` body | `POST /provide/v1/search` body | Expected |
|---|---|---|---|
| `…0001` | `{"identifier":"TST-001","scope":"local"}` | `{"dangerousGoodsCode":{"operator":"EQ","code":"1"}}` | `TST-001` found 2 (`…0005`, `…0001`) / search 1 row |
| `…0002` | `{"identifier":"CONT-100","scope":"local"}` (used equipment) | `{"acceptanceCountry":{"operator":"NE","country":"EE"},"transportMode":{"operator":"EQ","mode":"3"}}` | found 1 / 1 row `TST-002` |
| `…0003` | `{"identifier":"IMO9321483","scope":"existence"}` or `CONT-200` / `CONT-201` (carried) | `{"transportMode":{"operator":"EQ","mode":"1"}}` | registered `true` / sea row |
| `…0004` | `{"identifier":"OH-LKA","scope":"local"}` | `{"transportMode":{"operator":"EQ","mode":"4"}}` | found 1 / 1 row |
| `…0005` | `{"identifier":"TST-001","scope":"local"}` (second trip) | `{"mainTransportId":{"operator":"EQ","id":"TST-001"}}` | newest first: `…0005`, `…0001` |
| `…0006` | `{"identifier":"WAGON-77","scope":"local"}` | `{"transportMode":{"operator":"EQ","mode":"2"}}` | found 1 / rail row |

Fetch a dataset itself with `POST /provide/v1/dataset`, body
`{"uil":{"gateId":"EU-EE","platformId":"mock","datasetId":"11111111-0000-4000-8000-000000000001"},"subsets":["EU01"]}`;
the content comes from the `mock` platform (the same for any id), not from the stored row.
A peer gate asks the same through `POST /services/msh` ([../as4-msh.md](../as4-msh.md)).

What to ask for the plates of `…0007`–`…0014` and the expected answers are cases 7.1–7.9 in
[../xroad-provide.md](../xroad-provide.md).

Rows for sea, air and rail were checked through the admin API / SQL only; the cases in
`xroad-provide.md` (4.5–4.9, 6.2–6.6) are the observed ones, the others are derived from the same
columns (**derived**).

## Loading

The third set (`…0015`–`…0029`) is loaded by the migration again:
`changelog/20261214-load-test-consignments-3.sql` (`context:dev,prelive`; local development, dev and
prelive) and, for an environment that runs the Liquibase context `test`, by
`changelog/20261215-load-test-consignments-3-test.sql` (`context:test`, the same rows). The first two sets (`…0001`–`…0014`) are not loaded. They were a `context:dev,prelive` Liquibase
changeset for a short time; `changelog/20261116-deactivate-test-consignments.sql` then appended an `INACTIVE`
row per dataset in every environment that had loaded them, so they no longer match `ACTIVE` lookups and stay
in the history. The test cases that depend on them (cases 4.5–4.9, 6.2–6.6 and section 7 of
[../xroad-provide.md](../xroad-provide.md)) answer as documented only on a database where those rows have
been loaded again.

To load them again, run `python3 docs/test-cases/data/generate.py`. It writes
`DSL/Liquibase/test/test-consignments.sql` (not committed). Run its `INSERT`s with `psql`; a dataset that
already has an `INACTIVE` row needs a newer `ACTIVE` row, which the same `INSERT` provides.

Check:

```sql
SELECT dataset_id, main_transport_id FROM consignments
WHERE dataset_id::text LIKE '11111111-0000-4000-8000-%' ORDER BY dataset_id;
```

## Changing the data

Edit `CASES` in `docs/test-cases/data/generate.py`, run `python3 docs/test-cases/data/generate.py`,
commit the regenerated SQL, and update the expected answers in the case files. Do not edit an
applied changeset in place (Liquibase checksum): add a further changeset (a new `CASES` dict in the generator).

## Notes

- Road datasets accepted more than 14 days ago are marked `INACTIVE` by the hourly
  `expire-identifiers` job (CronManager). Where CronManager runs, the road cases change once their acceptance date is 14 days old:
  `…001`, `…002`, `…005` after 2026-11-15, `…007`–`…014` from 2026-11-19 to 2026-11-23. Add a new
  changeset with new dates before using them then.
- The stored `xml` column holds a minimal `ParameterIDSetCriteria`, not a full FTI004 message; the
  cases only read the denormalised columns.
- Registry authorities used by the cases (`EE/GOV/70000093/ants` with `EU01,EU02`, `…70000099/testSubsystem`
  with `EU01`) are dev fixtures in `registry/authorities/`; confirm they exist in the target registry.

The platform data behind rows `…0015`–`…0029` (what the detail view and the X-Road `dataset` call return) is generated from the same `CASES_3` by `scripts/generate-rich-mock-dataset.py`; after changing a case run `python3 scripts/sync-mock-datasets.py`.
