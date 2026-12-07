#!/usr/bin/env python3
"""
Reproducible upstream APL fetcher & auditor for github.com/wowsims/forever.
Usage:
    python3 tools/audit_wowsims_apls.py            # inspect latest master commit & list all spec APLs
    python3 tools/audit_wowsims_apls.py --ref <sha> # inspect a specific pinned commit
"""
import argparse
import json
import sys
import urllib.request

REPO = "wowsims/forever"
API = f"https://api.github.com/repos/{REPO}"
RAW = f"https://raw.githubusercontent.com/{REPO}"

SPEC_SOURCES = {
    "WARRIOR:arms":         "ui/specs/warrior/dps/apls/arms.apl.json",
    "WARRIOR:fury":         "ui/specs/warrior/dps/apls/fury.apl.json",
    "WARRIOR:protection":   "ui/specs/warrior/protection/apls/default.apl.json",
    "PALADIN:protection":   "ui/specs/paladin/protection/apls/default.apl.siml",
    "PALADIN:retribution":  "ui/specs/paladin/retribution/apls/default.apl.siml",
    "HUNTER:beastmastery":  "ui/specs/hunter/dps/apls/turret_hawk.apl.siml",
    "HUNTER:marksmanship":  "ui/specs/hunter/dps/apls/turret.apl.siml",
    "HUNTER:survival":      "ui/specs/hunter/dps/apls/melee.apl.siml",
    "ROGUE:assassination":  "ui/specs/rogue/dps/apls/default.apl.json",
    "ROGUE:combat":         "ui/specs/rogue/dps/apls/default.apl.json",
    "ROGUE:subtlety":       "ui/specs/rogue/dps/apls/default.apl.json",
    "PRIEST:shadow":        "ui/specs/priest/dps/defaults.siml",
    "SHAMAN:elemental":     "ui/specs/shaman/elemental/defaults.siml",
    "SHAMAN:enhancement":   "ui/specs/shaman/enhancement/builds/default.build.json",
    "MAGE:arcane":          "ui/specs/mage/dps/apls/arcane.apl.json",
    "MAGE:fire":            "ui/specs/mage/dps/apls/deepFire.apl.json",
    "MAGE:frost":           "ui/specs/mage/dps/apls/frost.apl.json",
    "WARLOCK:affliction":   "ui/specs/warlock/dps/builds/aff_wrack.build.json",
    "WARLOCK:demonology":   "ui/specs/warlock/dps/builds/demo_fire_brand.build.json",
    "WARLOCK:destruction":  "ui/specs/warlock/dps/builds/destro.build.json",
    "DRUID:balance":        "ui/specs/druid/balance/defaults.siml",
    "DRUID:feral":          "ui/specs/druid/feralcat/apls/adaptive.apl.siml",
}


def fetch_json(url):
    req = urllib.request.Request(url, headers={"User-Agent": "TigerUI-WoWSims-Audit"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return json.loads(resp.read().decode("utf-8"))


def fetch_text(url):
    req = urllib.request.Request(url, headers={"User-Agent": "TigerUI-WoWSims-Audit"})
    with urllib.request.urlopen(req, timeout=20) as resp:
        return resp.read().decode("utf-8")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ref", default="master", help="Git ref or commit SHA in wowsims/forever")
    args = parser.parse_args()

    commit = fetch_json(f"{API}/commits/{args.ref}")
    sha = commit["sha"]
    date = commit["commit"]["committer"]["date"]
    print(f"Repository: https://github.com/{REPO}")
    print(f"Commit SHA: {sha}")
    print(f"Committed : {date}\n")

    ok_count = 0
    for spec, rel in SPEC_SOURCES.items():
        url = f"{RAW}/{sha}/{rel}"
        try:
            body = fetch_text(url)
            ok_count += 1
            print(f"[OK] {spec:22s} -> {rel} ({len(body)} bytes)")
        except Exception as exc:
            print(f"[ERR] {spec:21s} -> {rel}: {exc}", file=sys.stderr)
    print(f"\nVerified {ok_count}/{len(SPEC_SOURCES)} WoWSims Forever spec APL files.")


if __name__ == "__main__":
    main()
