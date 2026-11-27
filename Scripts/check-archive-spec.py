#!/usr/bin/env python3
"""Check Swift-written files and golden fixtures against the independent spec."""

import json
from pathlib import Path
import sys
import zipfile

from jsonschema import Draft202012Validator

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "spec"
sys.dont_write_bytecode = True
sys.path.insert(0, str(SPEC / "tools"))
from validate_askept import InvalidArchive, validate


def main(args):
    if len(args) != 1:
        return "usage: check-archive-spec.py <Swift archive test output directory>"
    generated = Path(args[0])
    schemas = {}
    for name in ("manifest", "record"):
        schema = json.loads((SPEC / "schemas" / f"{name}.schema.json").read_text())
        Draft202012Validator.check_schema(schema)
        schemas[name] = Draft202012Validator(schema)

    forward = SPEC / "examples" / "forward-compat"
    accepted = [
        SPEC / "examples" / "demo-townhouse.askept",
        forward / "newer-minor-understood.askept",
        forward / "newer-minor-held.askept",
        generated / "swift.askept",
        generated / "swift-clone.askept",
        generated / "swift-distinct-json-keys.askept",
        generated / "swift-canonically-equivalent-keys.askept",
    ]
    for file in accepted:
        manifest, record = validate(file)
        schemas["manifest"].validate(manifest)
        schemas["record"].validate(record)

    rejected = sorted(generated.glob("reject-*.askept"))
    if len(rejected) < 16:
        return "Swift archive tests did not generate the corruption corpus"
    duplicate_cases = {"manifest", "record", "nested", "schedule", "unknown", "escaped", "identical", "conflicting"}
    if any(not (generated / f"reject-duplicate-json-{case}.askept").is_file() for case in duplicate_cases):
        return "Swift archive tests did not generate all duplicate JSON fixtures"
    if not (generated / "reject-unpaired-json-surrogate.askept").is_file():
        return "Swift archive tests did not generate the unpaired surrogate fixture"
    for file in [*rejected, forward / "newer-major.askept"]:
        try:
            validate(file)
        except (InvalidArchive, UnicodeError, zipfile.BadZipFile):
            continue
        return f"validator accepted {file.name}"
    print(f"archive-spec-ok ({len(accepted)} accepted, {len(rejected) + 1} rejected)")
    return None


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
