#!/usr/bin/env python3
"""Generates the per-gate configuration of the local two-gate stack into local/two-gate/.build/<gate>/.

    python3 local/two-gate/prepare.py

For each gate it writes
  constants.ini   the repo's constants.ini with OWN_GATE_ID replaced
  registry/       the repo's registry/ (authorities, platforms, trust anchors) with gates/ replaced by
                  the two gates of this stack, each pointing at the other's edelivery on the shared
                  `efti-g2g` Docker network, and mock-edelivery pointing at the own edelivery with the
                  own certificate (the gate itself plays that eDelivery platform).

The output is regenerated on every `gate.sh up`; it is git-ignored. The committed sources are
registry/, constants.ini, code/certs/own.crt (EU-EE) and local/two-gate/certs/lv/own.crt (EU-LV).
Standard library only, so it runs on any host with python3.
"""
import pathlib
import re
import shutil
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BUILD = HERE / ".build"

# slug -> gate. The slug is also the Docker network alias prefix (`<slug>-edelivery`) and the env file name.
GATES = {
    "ee": {"id": "EU-EE", "country": "EE", "cert": ROOT / "code/certs/own.crt"},
    "lv": {"id": "EU-LV", "country": "LV", "cert": HERE / "certs/lv/own.crt"},
}


def msh_url(slug):
    # The peer's edelivery by its alias on the shared efti-g2g network (compose.two-gate.yml).
    return f"http://{slug}-edelivery:8081/services/msh"


def pem_block(path):
    pem = path.read_text().strip()
    if not pem.startswith("-----BEGIN CERTIFICATE-----"):
        sys.exit(f"{path}: not a PEM certificate")
    return "\n".join("  " + line for line in pem.splitlines())


def gate_yaml(slug, gate):
    return (f"id: {gate['id']}\n"
            f"countryCode: {gate['country']}\n"
            f"eDeliveryUrl: {msh_url(slug)}\n"
            f"eDeliveryCert: |\n{pem_block(gate['cert'])}\n"
            f"status: ONLINE\n")


def mock_edelivery_yaml(slug, gate):
    return ("id: mock-edelivery\n"
            f"baseUrl: {msh_url(slug)}\n"
            "headers: {}\n"
            f"eDeliveryCert: |\n{pem_block(gate['cert'])}\n"
            "status: ONLINE\n")


def build(slug, gate):
    out = BUILD / slug
    if out.exists():
        shutil.rmtree(out)
    registry = out / "registry"
    for part in ("authorities", "platforms", "trust-anchors"):
        shutil.copytree(ROOT / "registry" / part, registry / part)
    (registry / "platforms/mock-edelivery.yml").write_text(mock_edelivery_yaml(slug, gate))
    (registry / "gates").mkdir()
    for other_slug, other in GATES.items():
        (registry / "gates" / f"{other['id']}.yml").write_text(gate_yaml(other_slug, other))

    constants = (ROOT / "constants.ini").read_text()
    constants, n = re.subn(r"(?m)^OWN_GATE_ID=.*$", f"OWN_GATE_ID={gate['id']}", constants)
    if n != 1:
        sys.exit("constants.ini: expected exactly one OWN_GATE_ID line")
    (out / "constants.ini").write_text(constants)
    print(f"{slug}: {gate['id']} -> {out.relative_to(ROOT)}")


if __name__ == "__main__":
    for slug, gate in GATES.items():
        build(slug, gate)
