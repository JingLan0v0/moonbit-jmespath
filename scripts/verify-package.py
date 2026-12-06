#!/usr/bin/env python3
"""Compare a release archive and optional installed dependency to a Git commit."""

import argparse
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True

from package_audit import audit_package


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", help="Archive to inspect; defaults to the source module's publish ZIP")
    parser.add_argument("--source", help="Complete source commit SHA; defaults to HEAD")
    parser.add_argument("--installed", help="Installed dependency to compare byte for byte")
    parser.add_argument("--receipt", help="Receipt JSON path; defaults to a unique package-audits directory")
    args = parser.parse_args()
    report = audit_package(
        Path.cwd(), archive=args.archive, source=args.source,
        installed=args.installed, receipt=args.receipt,
    )
    print("PACKAGE_AUDIT_SUMMARY " + json.dumps(report, ensure_ascii=True, separators=(",", ":")))
    return 0 if report["status"] == "passed" else 1


if __name__ == "__main__":
    raise SystemExit(main())
