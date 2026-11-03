#!/usr/bin/env python3
"""Writes the Postman collection and environment of the local two-gate stack (local/two-gate/).

    python3 local/two-gate/postman/build.py

Outputs (commit them together with this file):
  local/two-gate/postman/eFTI-Gate-two-gate.postman_collection.json
  local/two-gate/postman/two-gate.postman_environment.json
  docs/book/src/reference/collection.md   (the request list in the book)

The XML bodies are built from code/xml-mapper/xsd/<FTI>/sample.xml, with the UIL, the search
criteria and the message ids swapped for Postman variables, so they follow the schema samples.
Ports, tokens and the seeded datasets are environment variables; see local/two-gate/README.md.
Standard library only.
"""
import json
import pathlib
import re

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[2]
XSD = ROOT / "code/xml-mapper/xsd"

COLLECTION = HERE / "eFTI-Gate-two-gate.postman_collection.json"
ENVIRONMENT = HERE / "two-gate.postman_environment.json"
BOOK_PAGE = ROOT / "docs/book/src/reference/collection.md"

# Stable ids so that a re-import in Postman replaces the previous version instead of adding a copy.
COLLECTION_ID = "6f0e2a7c-2d1b-4c55-9a51-efa0e7a7e001"
ENVIRONMENT_ID = "6f0e2a7c-2d1b-4c55-9a51-efa0e7a7e002"

GATES = {
    "ee": dict(name="EU-EE", ruuter=27086, xroad=27087, edelivery=27081),
    "lv": dict(name="EU-LV", ruuter=28086, xroad=28087, edelivery=28081),
}

# --------------------------------------------------------------------------------------------
# Environment
# --------------------------------------------------------------------------------------------

ENV = [
    # Per-gate base URLs (all bound to 127.0.0.1, see local/two-gate/*.env).
    *[(f"{g}_{k}", f"http://127.0.0.1:{v[k]}" + ("/xroad" if k == "xroad" else ""), "default")
      for g, v in GATES.items() for k in ("ruuter", "xroad", "edelivery")],
    ("ee_gate", "EU-EE", "default"),
    ("lv_gate", "EU-LV", "default"),
    # Dev secrets from the repo's .env / registry/platforms/mock.yml. Not real credentials.
    ("internal_token", "dev-internal-service-token-change-me", "secret"),
    ("platform_key", "mock-secret-key", "secret"),
    ("platform_id", "mock", "default"),
    # X-Road clients (registry/authorities/): EU01 only, and EU01+EU02 (transport means).
    ("client_eu01", "EE/GOV/70000099/testSubsystem", "default"),
    ("client_tm", "EE/GOV/70000093/ants", "default"),
    ("xroad_user", "EE30101010007", "default"),
    # Seeded datasets (DSL/Liquibase/test/test-consignments*.sql).
    ("ee_ds_tst001", "11111111-0000-4000-8000-000000000001", "default"),
    ("ee_ds_tst002", "11111111-0000-4000-8000-000000000002", "default"),
    ("lv_ds_lvab123", "22222222-0000-4000-8000-000000000001", "default"),
    ("lv_ds_tst001", "22222222-0000-4000-8000-000000000002", "default"),
]

# --------------------------------------------------------------------------------------------
# Script snippets
# --------------------------------------------------------------------------------------------

# Collection pre-request: one fresh UUID per request, usable in headers and bodies as {{rid}}.
PRE_COLLECTION = [
    "// One fresh UUID per request: X-Road-Id / X-Request-Id and the XML message ids use {{rid}}.",
    "pm.variables.set('rid', pm.variables.replaceIn('{{$guid}}'));",
]


def status(code):
    return [f"pm.test('status {code}', () => pm.response.to.have.status({code}));"]


def json_has(*paths):
    """Tests that each dotted path exists in the JSON body."""
    out = ["const body = pm.response.json();"]
    for p in paths:
        out.append(f"pm.test('body has {p}', () => pm.expect(body).to.have.nested.property('{p}'));")
    return out


def json_eq(path, value):
    v = json.dumps(value)
    return [f"pm.test('{path} = {v}', () => pm.expect(pm.response.json()).to.have.deep.nested.property('{path}', {v}));"]


def body_contains(text):
    t = json.dumps(text)
    return [f"pm.test('body contains ' + {t}, () => pm.expect(pm.response.text()).to.include({t}));"]


def save_header(header, var):
    return [
        f"const v = pm.response.headers.get('{header}');",
        f"if (v) pm.collectionVariables.set('{var}', v);",
        "pm.collectionVariables.set('poll_tries', 0);",
    ]


def pending():
    return [
        "pm.test('pending: x-poll-more true and an x-search-id', () => {",
        "  pm.expect(pm.response.headers.get('x-poll-more')).to.eql('true');",
        "  pm.expect(pm.response.headers.get('x-search-id')).to.be.a('string');",
        "});",
    ]


# A poll waits a moment first; in the Collection Runner / Newman it re-polls itself (max 10 times)
# while the gate still answers x-poll-more: true. In the Postman UI just press Send again.
PRE_POLL = ["setTimeout(() => {}, 1500);"]


def poll_until_done(assertions):
    return [
        "const more = pm.response.headers.get('x-poll-more');",
        "const tries = Number(pm.collectionVariables.get('poll_tries') || 0);",
        "if (more === 'true' && tries < 10) {",
        "  pm.collectionVariables.set('poll_tries', tries + 1);",
        "  postman.setNextRequest(pm.info.requestName);",
        "} else {",
        "  pm.test('status 200', () => pm.response.to.have.status(200));",
        "  pm.test('x-poll-more false (all peers answered)', () => pm.expect(more).to.eql('false'));",
        *["  " + a for a in assertions],
        "}",
    ]


def rows_from(gate_var, path=""):
    """Asserts a search answer (array, or object with consignments) holds a row of gate_var."""
    sel = f"pm.response.json(){path}"
    return [
        f"pm.test('a row from ' + pm.variables.get('{gate_var}'), () => "
        f"pm.expect({sel}.map(r => r.uil.gateId)).to.include(pm.variables.get('{gate_var}')));",
    ]


# --------------------------------------------------------------------------------------------
# Request builders
# --------------------------------------------------------------------------------------------

def req(name, method, url, headers=None, body=None, lang="json", tests=None, pre=None, desc=""):
    item = {
        "name": name,
        "request": {
            "method": method,
            "header": [{"key": k, "value": v} for k, v in (headers or {}).items()],
            "url": url,
        },
    }
    if desc:
        item["request"]["description"] = desc
    if body is not None:
        raw = json.dumps(body, indent=2) if lang == "json" and not isinstance(body, str) else body
        item["request"]["body"] = {"mode": "raw", "raw": raw, "options": {"raw": {"language": lang}}}
    events = []
    if pre:
        events.append({"listen": "prerequest", "script": {"type": "text/javascript", "exec": pre}})
    if tests:
        events.append({"listen": "test", "script": {"type": "text/javascript", "exec": tests}})
    if events:
        item["event"] = events
    return item


def folder(name, items, desc=""):
    f = {"name": name, "item": items}
    if desc:
        f["description"] = desc
    return f


def xroad_headers(client="{{client_eu01}}", json_body=True, xroad_id="{{rid}}"):
    h = {}
    if json_body:
        h["Content-Type"] = "application/json"
    if client:
        h["X-Road-Client"] = client
    if xroad_id:
        h["X-Road-Id"] = xroad_id
    return h


def internal_headers(content="application/json"):
    h = {"X-Internal-Service-Token": "{{internal_token}}", "X-Request-Id": "{{rid}}"}
    if content:
        h["Content-Type"] = content
    return h


# --------------------------------------------------------------------------------------------
# XML bodies from the schema samples
# --------------------------------------------------------------------------------------------

def sample(fti):
    return (XSD / fti / "sample.xml").read_text()


def with_ids(xml):
    """Message id and query id unique per send."""
    xml = xml.replace("0f6c30b4-89b5-11f1-a20a-3c9c0f2eb459", "{{rid}}")
    return xml.replace("17022113-89b5-11f1-bec0-3c9c0f2eb459", "{{$guid}}")


def with_uil(xml, gate, dataset):
    xml = xml.replace("<GateID>EU-EE</GateID>", f"<GateID>{gate}</GateID>")
    xml = xml.replace("<PlatformID>mock</PlatformID>", "<PlatformID>{{platform_id}}</PlatformID>")
    return xml.replace("550e8400-e29b-41d4-a716-446655440000", dataset)


def fti009(gate, dataset):
    return with_ids(with_uil(sample("FTI009"), gate, dataset)).replace("<SubsetID>EE05b</SubsetID>",
                                                                        "<SubsetID>EU01</SubsetID>")


def fti025(gate, dataset):
    return with_ids(with_uil(sample("FTI025"), gate, dataset))


def fti019(plate):
    criteria = (
        "<ParameterSearchCriteria>\n"
        "      <MainCarriageTransportMeansIDParameterScope>\n"
        "        <SubtypeCode>EQ</SubtypeCode>\n"
        f"        <ID>{plate}</ID>\n"
        "      </MainCarriageTransportMeansIDParameterScope>\n"
        "    </ParameterSearchCriteria>"
    )
    xml = re.sub(r"<ParameterSearchCriteria>.*</ParameterSearchCriteria>", criteria, sample("FTI019"),
                 flags=re.S)
    return with_ids(xml)


def fti004(gate):
    # A fresh datasetId per upload, so repeated sends don't stack versions on one dataset.
    return with_ids(with_uil(sample("FTI004"), gate, "{{$guid}}"))


SHORT_CRITERIA = (
    "<ParameterIDSetCriteria>"
    "<MainCarriageTransportMeansIDParameterScope><ID>PM-555</ID></MainCarriageTransportMeansIDParameterScope>"
    "<MainCarriageModeCodeParameterScope><TransportModeParameterCode>3</TransportModeParameterCode>"
    "</MainCarriageModeCodeParameterScope>"
    "<CarrierAcceptanceCountryParameterScope><CountryID>EE</CountryID></CarrierAcceptanceCountryParameterScope>"
    "</ParameterIDSetCriteria>"
)

# --------------------------------------------------------------------------------------------
# Folders
# --------------------------------------------------------------------------------------------


def health():
    items = []
    for g, v in GATES.items():
        G = g.upper()
        items += [
            req(f"{G} ruuter health/ready", "GET", f"{{{{{g}_ruuter}}}}/efti/health/ready",
                tests=status(200) + body_contains("OK")),
            req(f"{G} ruuter-xroad health/ready", "GET", f"{{{{{g}_xroad}}}}/health/ready",
                tests=status(200)),
            req(f"{G} edelivery MSH up", "GET", f"{{{{{g}_edelivery}}}}/services/msh",
                tests=status(200) + body_contains("eDelivery MSH endpoint is up")),
        ]
    return folder("0. Health", items, "Both gates answer: Ruuter (DB reachable), Ruuter-xroad, edelivery.")


def ca_gate(g, peer):
    """CA -> Gate over the X-Road provider API of gate g; remote calls go to peer over AS4."""
    G, P = g.upper(), peer.upper()
    x = f"{{{{{g}_xroad}}}}/provide"
    own_ds = "{{ee_ds_tst001}}" if g == "ee" else "{{lv_ds_lvab123}}"
    peer_ds = "{{lv_ds_lvab123}}" if g == "ee" else "{{ee_ds_tst001}}"
    peer_only_plate = "LV-AB123" if g == "ee" else "TST-002"
    peer_only_vessel = "IMO9876543" if g == "ee" else "IMO9321483"
    sid, tsid, drid = f"{g}_search_id", f"{g}_tm_search_id", f"{g}_dataset_rid"
    own_gate, peer_gate = f"{g}_gate", f"{peer}_gate"

    identity = folder("Identity guard", [
        req(f"{G} openapi (public)", "GET", f"{x}/openapi", tests=status(200) + json_has("openapi", "paths")),
        req(f"{G} echo", "POST", f"{x}/v1/echo",
            {**xroad_headers(), "X-Road-UserId": "{{xroad_user}}"}, {"hello": "world"},
            tests=status(200) + json_eq("authority.id", "auth-xroad-test") + json_eq("echo.hello", "world")),
        req(f"{G} echo - no X-Road-Client -> 401", "POST", f"{x}/v1/echo", xroad_headers(client=None), {},
            tests=status(401) + json_eq("code", "UNAUTHORIZED")),
        req(f"{G} echo - unknown client -> 403", "POST", f"{x}/v1/echo",
            xroad_headers(client="EE/GOV/99999999/x"), {}, tests=status(403) + json_eq("code", "FORBIDDEN")),
        req(f"{G} echo - no X-Road-Id -> 400", "POST", f"{x}/v1/echo", xroad_headers(xroad_id=None), {},
            tests=status(400) + json_eq("code", "MISSING_REQUIRED_HEADER")),
        req(f"{G} echo - X-Road-Id not a UUID -> 400", "POST", f"{x}/v1/echo",
            xroad_headers(xroad_id="not-a-uuid"), {}, tests=status(400) + json_eq("code", "INVALID_REQUEST_ID")),
        req(f"{G} subsets", "GET", f"{x}/v1/subsets", xroad_headers(json_body=False),
            tests=status(200) + json_eq("authorityId", "auth-xroad-test") + json_eq("subsets", ["EU01"])),
    ])

    search = folder("Search", [
        req(f"{G} search - local hit TST-001", "POST", f"{x}/v1/search", xroad_headers(),
            {"mainTransportId": {"operator": "EQ", "id": "TST-001"}},
            tests=status(200) + rows_from(own_gate),
            desc="A local hit answers at once from this gate and does not fan out (by design)."),
        req(f"{G} search - {peer_only_plate} (only at {GATES[peer]['name']}) starts fan-out", "POST",
            f"{x}/v1/search", xroad_headers(), {"mainTransportId": {"operator": "EQ", "id": peer_only_plate}},
            tests=status(200) + pending() + save_header("x-search-id", sid),
            desc=f"No local hit, so the gate asks {GATES[peer]['name']} over AS4 (FTI019) and answers "
                 "`[]` with `x-poll-more: true` and `x-search-id`. Poll with the next request."),
        req(f"{G} search - poll {peer_only_plate}", "POST", f"{x}/v1/search", xroad_headers(),
            {"poll": True, "searchId": f"{{{{{sid}}}}}"}, pre=PRE_POLL,
            tests=poll_until_done(rows_from(peer_gate)),
            desc="Same searchId, new X-Road-Id. Rows from the peer gate carry only `uil` and "
                 "`mainTransportId` (what xml-mapper's FTI021 -> JSON gives)."),
        req(f"{G} search - by transport mode (road)", "POST", f"{x}/v1/search", xroad_headers(),
            {"transportMode": {"operator": "EQ", "mode": "3"}}, tests=status(200)),
        req(f"{G} search - poll without searchId -> 400", "POST", f"{x}/v1/search", xroad_headers(),
            {"poll": True}, tests=status(400)),
    ])

    tm = folder("Transport means (EU02)", [
        req(f"{G} transport-means - existence TST-001", "POST", f"{x}/v1/transport-means",
            xroad_headers("{{client_tm}}"), {"identifier": "TST-001", "scope": "existence"},
            tests=status(200) + json_eq("registered", True)),
        req(f"{G} transport-means - local TST-001", "POST", f"{x}/v1/transport-means",
            xroad_headers("{{client_tm}}"), {"identifier": "TST-001"},
            tests=status(200) + json_eq("scope", "local") + rows_from(own_gate, ".consignments")),
        req(f"{G} transport-means - allgates {peer_only_vessel} starts fan-out", "POST",
            f"{x}/v1/transport-means", xroad_headers("{{client_tm}}"),
            {"identifier": peer_only_vessel, "scope": "allgates"},
            tests=status(200) + pending() + save_header("x-search-id", tsid)),
        req(f"{G} transport-means - poll {peer_only_vessel}", "POST", f"{x}/v1/transport-means",
            xroad_headers("{{client_tm}}"), {"poll": True, "searchId": f"{{{{{tsid}}}}}"}, pre=PRE_POLL,
            tests=poll_until_done(rows_from(peer_gate, ".consignments")),
            desc="Known issue: the polled answer has `identifier: \"\"` (transport-means.yml poll path)."),
        req(f"{G} transport-means - client without EU02 -> 403", "POST", f"{x}/v1/transport-means",
            xroad_headers(), {"identifier": "TST-001", "scope": "existence"},
            tests=status(403) + json_eq("code", "FORBIDDEN_SUBSET")),
        req(f"{G} transport-means - missing identifier -> 400", "POST", f"{x}/v1/transport-means",
            xroad_headers("{{client_tm}}"), {}, tests=status(400) + json_eq("code", "BAD_REQUEST_GENERAL")),
        req(f"{G} transport-means - invalid scope -> 400", "POST", f"{x}/v1/transport-means",
            xroad_headers("{{client_tm}}"), {"identifier": "TST-001", "scope": "everywhere"},
            tests=status(400) + json_eq("code", "BAD_REQUEST_GENERAL")),
    ])

    def uil(gate_var, ds):
        return {"gateId": f"{{{{{gate_var}}}}}", "platformId": "{{platform_id}}", "datasetId": ds}

    dataset = folder("Dataset and follow-up", [
        req(f"{G} dataset - local ({GATES[g]['name']})", "POST", f"{x}/v1/dataset", xroad_headers("{{client_tm}}"),
            {"uil": uil(own_gate, own_ds), "subsets": ["EU01"]},
            tests=status(200) + json_has("consignment", "xml") + json_eq("uil.gateId", GATES[g]["name"])),
        req(f"{G} dataset - remote ({GATES[peer]['name']}, AS4 FTI009)", "POST", f"{x}/v1/dataset",
            xroad_headers("{{client_tm}}"), {"uil": uil(peer_gate, peer_ds), "subsets": ["EU01"]},
            pre=[f"pm.collectionVariables.set('{drid}', pm.variables.get('rid'));"],
            tests=status(200) + json_has("consignment", "xml") + json_eq("uil.gateId", GATES[peer]["name"]),
            desc="The content comes from the mock platform (MOCK-PLATE-1), not from the stored identifiers."),
        req(f"{G} dataset - subset not held -> 403", "POST", f"{x}/v1/dataset", xroad_headers("{{client_tm}}"),
            {"uil": uil(own_gate, own_ds), "subsets": ["EU09"]},
            tests=status(403) + json_eq("code", "FORBIDDEN_SUBSET")),
        req(f"{G} dataset - missing uil/subsets -> 400", "POST", f"{x}/v1/dataset", xroad_headers("{{client_tm}}"),
            {}, tests=status(400) + json_eq("code", "BAD_REQUEST_GENERAL")),
        req(f"{G} follow-up - remote ({GATES[peer]['name']}, AS4 FTI025)", "POST", f"{x}/v1/follow-up",
            xroad_headers("{{client_tm}}"),
            {"uil": uil(peer_gate, peer_ds), "referenceIds": [f"{{{{{drid}}}}}"],
             "message": "Please confirm the cargo weight"},
            tests=status(201) + json_eq("gateId", GATES[peer]["name"]),
            desc="referenceIds = the X-Road-Id of the remote dataset request above."),
        req(f"{G} follow-up - local ({GATES[g]['name']})", "POST", f"{x}/v1/follow-up",
            xroad_headers("{{client_tm}}"),
            {"uil": uil(own_gate, own_ds), "referenceIds": ["{{$guid}}"], "message": "Local follow-up"},
            tests=status(201)),
        req(f"{G} follow-up - empty body -> 400", "POST", f"{x}/v1/follow-up", xroad_headers("{{client_tm}}"),
            {}, tests=status(400) + json_eq("code", "BAD_REQUEST_GENERAL")),
    ])

    return folder(f"1{'a' if g == 'ee' else 'b'}. CA -> Gate {GATES[g]['name']} (X-Road provider, :{GATES[g]['xroad']})",
                  [identity, search, tm, dataset],
                  f"A competent authority calls {GATES[g]['name']} through its X-Road provider API "
                  f"(`/xroad/provide/**` on ruuter-xroad). Remote requests travel to "
                  f"{GATES[peer]['name']} over AS4. Locally there is no Security Server: the request "
                  "sets `X-Road-Client` and `X-Road-Id` itself.")


def g2g(g, peer):
    """Gate g sends FTI requests to peer through its own edelivery send API."""
    G, P = g.upper(), peer.upper()
    e = f"{{{{{g}_edelivery}}}}/api/v1/send/{{{{{peer}_gate}}}}"
    peer_gate = f"{{{{{peer}_gate}}}}"
    peer_ds = "{{lv_ds_lvab123}}" if peer == "lv" else "{{ee_ds_tst001}}"
    peer_tst001 = "{{lv_ds_tst001}}" if peer == "lv" else "{{ee_ds_tst001}}"
    h = internal_headers("text/xml")
    return folder(f"2{'a' if g == 'ee' else 'b'}. G2G {GATES[g]['name']} -> {GATES[peer]['name']} (AS4 via edelivery :{GATES[g]['edelivery']})", [
        req(f"{G}->{P} FTI019 search TST-001", "POST", e, h, fti019("TST-001"), "xml",
            tests=status(200) + body_contains("FTI021SearchIdentifierResponse")
            + ["pm.test('answer holds the peer dataset', () => pm.expect(pm.response.text()).to.include(pm.variables.replaceIn('"
               + peer_tst001 + "')));"]),
        req(f"{G}->{P} FTI009 dataset", "POST", e, h, fti009(peer_gate, peer_ds), "xml",
            tests=status(200) + body_contains("FTI010GetCmdsResponse")),
        req(f"{G}->{P} FTI025 follow-up", "POST", e, h, fti025(peer_gate, peer_ds), "xml",
            tests=["pm.test('status 2xx', () => pm.expect(pm.response.code).to.be.within(200, 299));"]
            + body_contains("FTI030LodgeFollowUpCommResponse")),
        req(f"{G}->{P} send without token -> 401", "POST", e, {"Content-Type": "text/xml"}, fti019("TST-001"),
            "xml", tests=status(401)),
        req(f"{G} send to unknown party -> 400", "POST", f"{{{{{g}_edelivery}}}}/api/v1/send/EU-XX", h,
            fti019("TST-001"), "xml", tests=status(400) + body_contains("Unknown party")),
    ], f"The gate-internal edelivery API (`/api/v1/send/{{party}}`) wraps the FTI XML in an AS4 message, "
       f"sends it to {GATES[peer]['name']}'s `/services/msh` and waits for the answer. This is what "
       "Ruuter calls for every remote request; here you call it directly.")


def inbound(g):
    """What the receiving edelivery calls on its own Ruuter after it unpacks an AS4 message."""
    G = g.upper()
    r = f"{{{{{g}_ruuter}}}}/efti/api/v1"
    own_gate = f"{{{{{g}_gate}}}}"
    own_ds = "{{ee_ds_tst001}}" if g == "ee" else "{{lv_ds_lvab123}}"
    own_tst001 = "{{ee_ds_tst001}}" if g == "ee" else "{{lv_ds_tst001}}"
    h = internal_headers("text/xml")
    return folder(f"3{'a' if g == 'ee' else 'b'}. G2G inbound handlers on {GATES[g]['name']} (ruuter :{GATES[g]['ruuter']})", [
        req(f"{G} search-xml (FTI019 -> FTI021)", "POST", f"{r}/consignments/search-xml?gateId={own_gate}", h,
            fti019("TST-001"), "xml",
            tests=status(200) + body_contains("FTI021SearchIdentifierResponse")
            + ["pm.test('answer holds the local TST-001 dataset', () => pm.expect(pm.response.text()).to.include(pm.variables.replaceIn('"
               + own_tst001 + "')));"],
            desc="edelivery passes `gateId` = the receiving gate's own id (`RequestKey.senderId` on the "
                 "inbound key), so the search runs on this gate's rows."),
        req(f"{G} dataset-xml (FTI009 -> FTI010)", "POST", f"{r}/dataset-xml", h, fti009(own_gate, own_ds), "xml",
            tests=status(200) + body_contains("FTI010GetCmdsResponse")),
        req(f"{G} follow-up-xml (FTI025 -> FTI030)", "POST", f"{r}/follow-up-xml", h, fti025(own_gate, own_ds),
            "xml", tests=status(201) + body_contains("FTI030LodgeFollowUpCommResponse")),
        req(f"{G} AS4 edge /services/msh - JSON -> 415", "POST", f"{{{{{g}_ruuter}}}}/services/msh",
            {"Content-Type": "application/json"}, {}, tests=status(415)),
        req(f"{G} AS4 edge /services/msh - malformed multipart -> 400", "POST", f"{{{{{g}_ruuter}}}}/services/msh",
            {"Content-Type": 'multipart/related; type="application/soap+xml"; boundary="b"'},
            "--b\r\nContent-Type: application/soap+xml\r\n\r\n<x/>\r\n--b--", "text",
            tests=status(400),
            desc="A SOAP fault from edelivery: proves Ruuter forwards /services/msh to edelivery."),
    ], "Called by edelivery, with the internal token, once an inbound AS4 message is unpacked. "
       "`/services/msh` is the public AS4 endpoint peers post to.")


def core_authority(g, peer):
    G = g.upper()
    r = f"{{{{{g}_ruuter}}}}/efti/api/v1"
    own_gate, peer_gate = f"{{{{{g}_gate}}}}", f"{{{{{peer}_gate}}}}"
    own_ds = "{{ee_ds_tst001}}" if g == "ee" else "{{lv_ds_lvab123}}"
    peer_ds = "{{lv_ds_lvab123}}" if g == "ee" else "{{ee_ds_tst001}}"
    h = internal_headers()
    uil = lambda gate, ds: {"gateId": gate, "platformId": "{{platform_id}}", "datasetId": ds}
    return folder(f"4{'a' if g == 'ee' else 'b'}. Core authority API on {GATES[g]['name']} (gate-internal, ruuter :{GATES[g]['ruuter']})", [
        req(f"{G} authority/search TST-001", "POST", f"{r}/authority/search", h,
            {"mainTransportId": {"operator": "EQ", "id": "TST-001"}}, tests=status(200)),
        req(f"{G} authority/dataset - local", "POST", f"{r}/authority/dataset", h,
            {"uil": uil(own_gate, own_ds), "subsets": ["EU01"]}, tests=status(200) + json_has("consignment")),
        req(f"{G} authority/dataset - remote", "POST", f"{r}/authority/dataset", h,
            {"uil": uil(peer_gate, peer_ds), "subsets": ["EU01"]}, tests=status(200) + json_has("consignment")),
        req(f"{G} GET authority/dataset/{{gate}}/{{platform}}/{{id}} - remote", "GET",
            f"{r}/authority/dataset/{peer_gate}/{{{{platform_id}}}}/{peer_ds}?subsets=EU01", internal_headers(None),
            tests=status(200) + json_has("consignment"),
            desc="Path form only; the same values as query parameters give 404."),
        req(f"{G} authority/follow-up - remote", "POST", f"{r}/authority/follow-up", h,
            {"uil": uil(peer_gate, peer_ds), "referenceIds": ["{{$guid}}"], "message": "Core API follow-up"},
            tests=["pm.test('status 2xx', () => pm.expect(pm.response.code).to.be.within(200, 299));"]),
        req(f"{G} GET follow-up/{{datasetId}}", "GET", f"{r}/follow-up/{own_ds}", internal_headers(None),
            tests=status(200)),
        req(f"{G} GET status/{{datasetId}}", "GET", f"{r}/status/{own_ds}", internal_headers(None),
            tests=status(200) + ["pm.test('one ACTIVE row', () => pm.expect(pm.response.json()[0].status).to.eql('ACTIVE'));"],
            desc="Without the datasetId path parameter the route answers 502 'Data layer unavailable'."),
        req(f"{G} authority/search - no token -> 401", "POST", f"{r}/authority/search",
            {"Content-Type": "application/json"}, {}, tests=status(401)),
    ], "The gate-internal API behind the X-Road adapter and the UI (needs `X-Internal-Service-Token`). "
       "Useful to tell an X-Road adapter problem from a core problem.")


def platform(g):
    G = g.upper()
    r = f"{{{{{g}_ruuter}}}}"
    own_gate = f"{{{{{g}_gate}}}}"
    other_gate = "EU-LV" if g == "ee" else "EU-EE"
    key = {"Content-Type": "text/xml", "X-Api-Key": "{{platform_key}}"}
    return folder(f"5{'a' if g == 'ee' else 'b'}. Platform -> Gate {GATES[g]['name']} (ruuter :{GATES[g]['ruuter']})", [
        req(f"{G} upload - short ParameterIDSetCriteria", "POST", f"{r}/platforms/v1/consignments/{{{{$guid}}}}",
            key, SHORT_CRITERIA, "xml", tests=status(201) + json_eq("gateId", GATES[g]["name"]),
            desc="REST upload: the datasetId is the path parameter, the body only the criteria."),
        req(f"{G} upload - full FTI004", "POST", f"{r}/platforms/v1/consignments", key, fti004(own_gate), "xml",
            tests=status(201) + json_eq("gateId", GATES[g]["name"]) + json_eq("status", "ACTIVE")),
        req(f"{G} upload - FTI004 for another gate -> 403", "POST", f"{r}/platforms/v1/consignments", key,
            fti004(other_gate), "xml", tests=status(403),
            desc="The UIL must belong to the authenticated platform and to this gate."),
        req(f"{G} upload - no X-Api-Key -> 401", "POST", f"{r}/platforms/v1/consignments",
            {"Content-Type": "text/xml"}, "<x/>", "xml", tests=status(401)),
        req(f"{G} upload - wrong X-Api-Key -> 401", "POST", f"{r}/platforms/v1/consignments",
            {"Content-Type": "text/xml", "X-Api-Key": "wrong"}, "<x/>", "xml", tests=status(401)),
        req(f"{G} upload over eDelivery path - consignments-xml (FTI004 -> FTI029)", "POST",
            f"{r}/platforms/v1/consignments-xml",
            {**internal_headers("text/xml"), "X-Platform-Id": "{{platform_id}}"}, fti004(own_gate), "xml",
            tests=status(201) + body_contains("FTI029UploadIdentifierResponse"),
            desc="What edelivery calls after a platform's AS4 FTI004 upload (gate-internal)."),
        req(f"{G} mock platform - GET dataset", "GET", f"{r}/mock-platform/v1/dataset/{{{{ee_ds_tst001}}}}",
            {"X-Api-Key": "{{platform_key}}"}, tests=status(200) + body_contains("SpecifiedSupplyChainConsignment"),
            desc="The mock platform the gate fetches datasets from (dev images only)."),
    ], "A freight platform registers consignment identifiers at its gate. The `mock` platform key is "
       "`X-Api-Key: mock-secret-key`.")


def known_issues():
    items = [
        req(f"{g.upper()} ping - 204 with content-length: 2", "POST", f"{{{{{g}_ruuter}}}}/efti/api/v1/ping",
            {**internal_headers(None), "Connection": "close"}, tests=status(204),
            desc="KNOWN ISSUE, fails in Postman/Newman. Ruuter answers `204 No Content` with "
                 "`content-length: 2` and no body (the route returns `\"\"`). curl shows 204; Postman's "
                 "client waits for the 2 bytes and times out (keep-alive) or aborts (`Connection: close`, "
                 "set here so it fails at once). Same `return: \"\"` + `status: 204` pattern in "
                 "admin js-error, users/revoke-token, DELETE users, DELETE consignments.")
        for g in GATES
    ]
    return folder("9. Known issues (expected to fail)", items,
                  "Requests that show a known defect. Excluded from `gate.sh smoke`; run them by hand.")


def collection():
    return {
        "info": {
            "_postman_id": COLLECTION_ID,
            "name": "eFTI Gate - local two-gate stack (EU-EE + EU-LV)",
            "description": (
                "Requests for the local two-gate stack in `local/two-gate/` (start it with "
                "`local/two-gate/gate.sh up`). Select the environment **eFTI two-gate (local)**.\n\n"
                "Generated by `local/two-gate/postman/build.py` - edit that script, not this file.\n\n"
                "Every request gets a fresh UUID in `{{rid}}` (X-Road-Id / X-Request-Id). Search and "
                "allgates transport-means are asynchronous: the first request stores `x-search-id`, the "
                "poll request uses it. In the Runner the poll repeats itself until `x-poll-more: false`; "
                "by hand, press Send again.\n\n"
                "Folders: 0 health, 1 CA->Gate (X-Road provider), 2 G2G over AS4, 3 G2G inbound handlers "
                "and the AS4 edge, 4 core authority API, 5 Platform->Gate, 9 known issues (expected to "
                "fail). a = EU-EE, b = EU-LV."
            ),
            "schema": "https://schema.getpostman.com/json/collection/v2.1.0/collection.json",
        },
        "event": [{"listen": "prerequest", "script": {"type": "text/javascript", "exec": PRE_COLLECTION}}],
        "variable": [
            {"key": k, "value": ""} for k in
            ("ee_search_id", "lv_search_id", "ee_tm_search_id", "lv_tm_search_id",
             "ee_dataset_rid", "lv_dataset_rid")
        ] + [{"key": "poll_tries", "value": "0"}],
        "item": [
            health(),
            ca_gate("ee", "lv"), ca_gate("lv", "ee"),
            g2g("ee", "lv"), g2g("lv", "ee"),
            inbound("ee"), inbound("lv"),
            core_authority("ee", "lv"), core_authority("lv", "ee"),
            platform("ee"), platform("lv"),
            known_issues(),
        ],
    }


def environment():
    return {
        "id": ENVIRONMENT_ID,
        "name": "eFTI two-gate (local)",
        "values": [{"key": k, "value": v, "type": t, "enabled": True} for k, v, t in ENV],
        "_postman_variable_scope": "environment",
    }


def book_page(coll):
    """The book's request list: one table per top-level folder."""
    def md(s):
        return s.replace("|", "\\|")

    def walk(items, prefix=""):
        for it in items:
            if "item" in it:
                yield from walk(it["item"], prefix + it["name"] + " / ")
            else:
                r = it["request"]
                yield prefix, it["name"], r["method"], r["url"], r.get("description", "")

    out = [
        "# The Postman collection",
        "",
        "<!-- Generated by local/two-gate/postman/build.py - do not edit by hand. -->",
        "",
        "Every request of `local/two-gate/postman/eFTI-Gate-two-gate.postman_collection.json`, by folder.",
        "`{{…}}` are environment variables ([Ports and credentials](./ports-and-credentials.md));",
        "`{{rid}}` is a fresh UUID per request. Each request checks the status shown in its name or, if",
        "none is shown, a 2xx answer and the key parts of the body.",
        "",
    ]
    for top in coll["item"]:
        out += [f"## {top['name']}", ""]
        if top.get("description"):
            out += [top["description"], ""]
        out += ["| Request | Method | URL | Note |", "|---|---|---|---|"]
        for sub, name, method, url, desc in walk(top["item"]):
            label = f"{sub}{name}" if sub else name
            out.append(f"| {md(label)} | `{method}` | `{md(url)}` | {md(desc.splitlines()[0]) if desc else ''} |")
        out.append("")
    return "\n".join(out)


if __name__ == "__main__":
    coll = collection()
    for path, data in ((COLLECTION, coll), (ENVIRONMENT, environment())):
        path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
        print(f"wrote {path.relative_to(ROOT)}")
    BOOK_PAGE.write_text(book_page(coll))
    print(f"wrote {BOOK_PAGE.relative_to(ROOT)}")
