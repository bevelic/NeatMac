#!/usr/bin/env python3
"""Extract localized string values from Apple .xcstrings files and check them with Vale."""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, List, Tuple

PLACEHOLDER_RE = re.compile(
    r"%(?:\d+\$)?(?:#@[^@]+@|[-+0 #]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|L|z|t|j)?[@dDiIuUxXoOfFeEgGcCsSpPaA%])"
    r"|\{[^}]*\}"
)


def is_empty_or_placeholder_only(text: str) -> bool:
    stripped = text.strip()
    if not stripped:
        return True
    without_placeholders = PLACEHOLDER_RE.sub("", stripped)
    # Treat strings left with only whitespace or basic punctuation as pure placeholders.
    return not re.search(r"[\w\u4e00-\u9fff]", without_placeholders)


def collect_string_units(node: object, path_parts: List[str], out: List[Tuple[str, str]]) -> None:
    if not isinstance(node, dict):
        return

    string_unit = node.get("stringUnit")
    if isinstance(string_unit, dict):
        value = string_unit.get("value")
        if isinstance(value, str) and not is_empty_or_placeholder_only(value):
            out.append((".".join(path_parts), value))

    variations = node.get("variations")
    if isinstance(variations, dict):
        for var_kind, var_map in variations.items():
            if isinstance(var_map, dict):
                for var_key, var_node in var_map.items():
                    collect_string_units(var_node, path_parts + ["variations", str(var_kind), str(var_key)], out)

    substitutions = node.get("substitutions")
    if isinstance(substitutions, dict):
        for sub_key, sub_node in substitutions.items():
            collect_string_units(sub_node, path_parts + ["substitutions", str(sub_key)], out)


def extract_xcstrings(file_path: str) -> List[Tuple[str, str, str, str, str]]:
    with open(file_path, "r", encoding="utf-8") as fh:
        data = json.load(fh)

    strings_map = data.get("strings")
    if not isinstance(strings_map, dict):
        return []

    records: List[Tuple[str, str, str, str, str]] = []
    for key, entry in strings_map.items():
        if not isinstance(entry, dict):
            continue
        localizations = entry.get("localizations")
        if not isinstance(localizations, dict):
            continue
        for locale, loc_node in localizations.items():
            extracted: List[Tuple[str, str]] = []
            collect_string_units(loc_node, [], extracted)
            for variant_path, text in extracted:
                records.append((file_path, str(key), str(locale), variant_path, text))
    return records


def main() -> int:
    default_config = str(Path(__file__).resolve().parent.parent / ".vale.ini")
    parser = argparse.ArgumentParser(description="Check .xcstrings entries with Vale.")
    parser.add_argument("--config", default=default_config, help="Path to .vale.ini")
    parser.add_argument("files", nargs="+", help="One or more .xcstrings files")
    args = parser.parse_args()

    if not shutil.which("vale"):
        print("Error: vale is not installed or not in PATH. Install via: brew install vale", file=sys.stderr)
        return 1

    all_records: List[Tuple[str, str, str, str, str]] = []
    for file_path in args.files:
        try:
            all_records.extend(extract_xcstrings(file_path))
        except Exception as exc:
            print(f"Error parsing {file_path}: {exc}", file=sys.stderr)
            return 1

    if not all_records:
        return 0

    has_error = False
    with tempfile.TemporaryDirectory(prefix="xcstrings-vale-") as tmpdir:
        meta_by_real_path: Dict[str, Tuple[str, str, str, str]] = {}
        txt_files: List[str] = []

        for idx, (src_file, key, locale, variant_path, text) in enumerate(all_records, start=1):
            tmp_file = os.path.join(tmpdir, f"{idx:06d}.txt")
            with open(tmp_file, "w", encoding="utf-8") as fh:
                fh.write(text)
                if not text.endswith("\n"):
                    fh.write("\n")
            meta_by_real_path[os.path.realpath(tmp_file)] = (src_file, key, locale, variant_path)
            txt_files.append(tmp_file)

        cmd = ["vale", f"--config={args.config}", "--output=JSON", *txt_files]
        proc = subprocess.run(cmd, capture_output=True, text=True)

        stdout = proc.stdout.strip()
        if not stdout:
            if proc.returncode != 0:
                if proc.stderr.strip():
                    print(proc.stderr.strip(), file=sys.stderr)
                return proc.returncode
            return 0

        try:
            report = json.loads(stdout)
        except json.JSONDecodeError:
            # Fallback if Vale emitted non-JSON output or runtime error.
            if stdout:
                print(stdout)
            if proc.stderr.strip():
                print(proc.stderr.strip(), file=sys.stderr)
            return proc.returncode if proc.returncode != 0 else 1

        for raw_path in sorted(report.keys()):
            alerts = report.get(raw_path) or []
            meta = meta_by_real_path.get(os.path.realpath(raw_path))
            if meta is None:
                src_file, key, locale, variant_path = raw_path, "", "", ""
            else:
                src_file, key, locale, variant_path = meta

            locale_col = f"{locale} ({variant_path})" if variant_path else locale
            for alert in alerts:
                rule = alert.get("Check", "")
                severity = str(alert.get("Severity", "")).lower()
                message = alert.get("Message", "")
                if severity == "error":
                    has_error = True
                print(f"{src_file} | {key} | {locale_col} | {rule} | {severity} | {message}")

    return 1 if has_error else 0


if __name__ == "__main__":
    sys.exit(main())
