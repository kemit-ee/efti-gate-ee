#!/usr/bin/env python3
"""Writes the Liquibase test-data changesets under DSL/Liquibase/test/.

    python3 docs/test-cases/data/generate.py

One changeset per gate:
  test-consignments.sql      gate EU-EE (docs/test-cases/, the local two-gate stack's first gate)
  test-consignments-lv.sql   gate EU-LV (the local two-gate stack's second gate, local/two-gate/)

Edit the CASES of a gate, regenerate, commit the SQL, and update the expected answers in
docs/test-cases/*.md and local/two-gate/. Never change an applied changeset in place (Liquibase
checksum): add a new changeset instead.
"""
import pathlib

PLATFORM = "mock"

# datasetId -> criteria. Keep the id suffix = case number.
CASES = {
    "11111111-0000-4000-8000-000000000001": dict(  # road, EE plate, EE -> LV, dangerous goods
        plate="TST-001", mode="3", type_code="31", reg="EE",
        accept=("20261101", "EE"), delivery=("20261102", "LV"),
        loading=("20261101", "EE"), unloading=("20261102", "LV"), dangerous="1"),
    "11111111-0000-4000-8000-000000000002": dict(  # road, DE plate with a trailer container
        plate="TST-002", mode="3", type_code="31", reg="DE",
        accept=("20261101", "DE"), delivery=("20261103", "EE"),
        loading=("20261101", "DE"), unloading=("20261103", "EE"), dangerous="0",
        used=["CONT-100"], used_cat="T10", used_reg="DE"),
    "11111111-0000-4000-8000-000000000003": dict(  # sea, FI -> EE
        plate="IMO9321483", mode="1", type_code="1513", reg="FI",
        accept=("20261030", "FI"), delivery=("20261101", "EE"),
        loading=("20261030", "FI"), unloading=("20261101", "EE"), dangerous="0",
        carried=["CONT-200", "CONT-201"], carried_cat="BPR"),
    "11111111-0000-4000-8000-000000000004": dict(  # air, SE -> EE
        plate="OH-LKA", mode="4", type_code="1100", reg="FI",
        accept=("20261101", "SE"), delivery=("20261101", "EE"),
        loading=("20261101", "SE"), unloading=("20261101", "EE"), dangerous="0"),
    "11111111-0000-4000-8000-000000000005": dict(  # road, same plate as 001 (second dataset, other trip)
        plate="TST-001", mode="3", type_code="31", reg="EE",
        accept=("20261103", "EE"), delivery=("20261103", "FI"),
        loading=("20261103", "EE"), unloading=("20261103", "FI"), dangerous="0"),
    "11111111-0000-4000-8000-000000000006": dict(  # rail, LV -> EE
        plate="WAGON-77", mode="2", type_code="2300", reg="LV",
        accept=("20261029", "LV"), delivery=("20261030", "EE"),
        loading=("20261029", "LV"), unloading=("20261030", "EE"), dangerous="0"),
}

# The second gate of local/two-gate/. TST-001 is also in EU-EE's data, so a cross-gate search for it
# answers from both gates; the other identifiers exist only here.
CASES_LV = {
    "22222222-0000-4000-8000-000000000001": dict(  # road, LV plate, LV -> EE
        plate="LV-AB123", mode="3", type_code="31", reg="LV",
        accept=("20261102", "LV"), delivery=("20261103", "EE"),
        loading=("20261102", "LV"), unloading=("20261103", "EE"), dangerous="0"),
    "22222222-0000-4000-8000-000000000002": dict(  # road, the EE truck TST-001 on a third trip, LV -> LT
        plate="TST-001", mode="3", type_code="31", reg="EE",
        accept=("20261102", "LV"), delivery=("20261103", "LT"),
        loading=("20261102", "LV"), unloading=("20261103", "LT"), dangerous="1"),
    "22222222-0000-4000-8000-000000000003": dict(  # road, LT plate with a trailer container
        plate="LT-XY987", mode="3", type_code="31", reg="LT",
        accept=("20261101", "LT"), delivery=("20261102", "LV"),
        loading=("20261101", "LT"), unloading=("20261102", "LV"), dangerous="0",
        used=["CONT-300"], used_cat="T10", used_reg="LT"),
    "22222222-0000-4000-8000-000000000004": dict(  # sea, Riga -> Tallinn with carried containers
        plate="IMO9876543", mode="1", type_code="1513", reg="LV",
        accept=("20261101", "LV"), delivery=("20261102", "EE"),
        loading=("20261101", "LV"), unloading=("20261102", "EE"), dangerous="0",
        carried=["CONT-400", "CONT-401"], carried_cat="BPR"),
}

ROOT = pathlib.Path(__file__).resolve().parents[3]

# (gate, cases, output file, changeset id, header comment)
TARGETS = [
    ("EU-EE", CASES, "DSL/Liquibase/test/test-consignments.sql", "efti:test-consignments-1",
     """-- Test consignments for docs/test-cases/. NOT part of the default run: db.changelog-master.yaml does
-- not include this file, only test/db.changelog-test.yaml does. How to load it:
-- docs/test-cases/data/README.md."""),
    ("EU-LV", CASES_LV, "DSL/Liquibase/test/test-consignments-lv.sql", "efti:test-consignments-lv-1",
     """-- Test consignments of the second gate (EU-LV) of the local two-gate stack, local/two-gate/. NOT part
-- of the default run: db.changelog-master.yaml does not include this file, only
-- test/db.changelog-test-lv.yaml does. How to load it: local/two-gate/README.md."""),
]


def arr(values, cast="text"):
    if not values:
        return "NULL"
    items = ", ".join(f"'{v}'" if cast == "text" else str(v) for v in values)
    return f"ARRAY[{items}]::{cast}[]" if cast == "text" else f"ARRAY[{items}]::integer[]"


def ts(day):
    return f"'{day[:4]}-{day[4:6]}-{day[6:]}T00:00:00Z'"


def row(gate, uid, k):
    used, carried = k.get("used", []), k.get("carried", [])
    xml = f"<ParameterIDSetCriteria><MainCarriageTransportMeansIDParameterScope><ID>{k['plate']}</ID></MainCarriageTransportMeansIDParameterScope></ParameterIDSetCriteria>"
    return f"""  ('{uid}', '{PLATFORM}', '{gate}', '{xml}', 'ACTIVE', '{k['mode']}',
   {ts(k['accept'][0])}, '{k['accept'][1]}', {ts(k['delivery'][0])}, '{k['delivery'][1]}', '{k['dangerous']}',
   '{k['plate']}', '{k['type_code']}', '{k['reg']}',
   {ts(k['loading'][0])}, '{k['loading'][1]}', {ts(k['unloading'][0])}, '{k['unloading'][1]}',
   {arr(used)}, {arr([k['used_cat']] * len(used)) if used else 'NULL'}, {arr([k['used_reg']] * len(used)) if used else 'NULL'}, {arr(list(range(1, len(used) + 1)), 'int') if used else 'NULL'},
   {arr(carried)}, {arr([k['carried_cat']] * len(carried)) if carried else 'NULL'}, {arr(list(range(1, len(carried) + 1)), 'int') if carried else 'NULL'})"""


def changeset(gate, cases, changeset_id, header):
    ids = ", ".join(f"'{u}'" for u in cases)
    rows = ",\n".join(row(gate, u, k) for u, k in cases.items())
    return f"""--liquibase formatted sql

-- Generated by docs/test-cases/data/generate.py - do not edit by hand.
{header}

--changeset {changeset_id}
INSERT INTO consignments (
  dataset_id, platform_id, gate_id, xml, status, transport_mode,
  acceptance_date, acceptance_country, delivery_date, delivery_country, dangerous_goods,
  main_transport_id, main_transport_type, transport_reg_country,
  loading_date, loading_country, unloading_date, unloading_country,
  used_equipment_ids, used_equipment_categories, used_equipment_countries, used_equipment_seq,
  carried_equipment_ids, carried_equipment_categories, carried_equipment_seq
) VALUES
{rows};

-- Append-only: undoing is a newer INACTIVE row per dataset, not a DELETE.
--rollback INSERT INTO consignments (dataset_id, platform_id, gate_id, xml, status) SELECT dataset_id, platform_id, gate_id, xml, 'INACTIVE' FROM consignments WHERE dataset_id IN ({ids});
"""


if __name__ == "__main__":
    for gate, cases, path, changeset_id, header in TARGETS:
        out = ROOT / path
        out.write_text(changeset(gate, cases, changeset_id, header))
        print(f"wrote {out}")
