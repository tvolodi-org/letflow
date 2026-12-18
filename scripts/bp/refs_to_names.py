#!/usr/bin/env python3
"""refs_to_names.py <area> [--check] -- rewrite the `path:LINE` code references of docs/bp/<area>.json to `path::NAME`.

A line reference moves with every edit above it; a reference to the NAME of an inventory item
(scripts/uat/bp_inventory.py) does not. For every `code_refs` entry `path:LINE` of the area's map the tool asks
the inventory which items contain that line and writes one `path::NAME` per item (a line shared by several
screens keeps the cover of each of them; duplicates within a task are dropped). The inventory of every area is
asked, because a map may point into an item of another area.

A reference stays in the line form when no item contains the line, or when the item's name is carried by more
than one item of the file (printed as `ambiguous`). Only `code_refs` are touched. Running it twice changes nothing.

    python3 scripts/bp/refs_to_names.py hr            # rewrite the map of the area (then: python3 scripts/bp/bp_doc.py hr)
    python3 scripts/bp/refs_to_names.py hr --check    # write nothing; exit 1 if a line reference could be converted

A SPLIT area (one that keeps a row per file, `docs/bp/<area>/rows/`) has a GENERATED map: the tool
writes the row files of the rows it changed, and the map is rebuilt from them
(`python3 scripts/bp/bp_doc.py --write <area>`). Writing the map itself would be lost at the next
write of the area.

Standard library only. `--root DIR` points at another checkout.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent


def load_catalog_module():
    spec = importlib.util.spec_from_file_location("check_catalog", HERE.parent / "uat" / "check_catalog.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


CAT = load_catalog_module()


def rows_dir(root: Path, area: str) -> Path:
    """The directory of the row files of a split area."""
    return root / "docs/bp" / area / "rows"


def is_split(root: Path, area: str) -> bool:
    """Is the map of the area generated from row files? The index file decides."""
    return (rows_dir(root, area) / "_order.json").is_file()


def names_for(items: list[dict], ref: str, notes: list[str]) -> list[str] | None:
    """The `path::NAME` references that replace `ref`, or None when it stays as it is."""
    if not isinstance(ref, str) or CAT.NAME_REF_RE.match(ref):
        return None
    m = CAT.REF_RE.match(ref)
    if not m:
        return None
    path, line = m.group(1), int(m.group(2))
    hits = [it for it in items if it["path"] == path and it["line"] <= line <= it["end"]]
    for it in hits:
        if len(CAT.named_items(items, path, it["name"])) != 1:
            notes.append(f"ambiguous, kept: {ref} (the name {it['name']!r} is carried by several items of the file)")
            return None
    return [f"{path}::{it['name']}" for it in hits] or None


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("area", choices=CAT.INV.AREA_NAMES)
    ap.add_argument("--check", action="store_true", help="write nothing; exit 1 if a reference could be converted")
    ap.add_argument("--root", default=str(HERE.parents[1]), help="product checkout (default: this one)")
    args = ap.parse_args(argv)
    root = Path(args.root).resolve()
    path = root / "docs/bp" / f"{args.area}.json"
    split = is_split(root, args.area)
    if split:
        directory = rows_dir(root, args.area)
        order = json.loads((directory / "_order.json").read_text(encoding="utf-8"))
        entries = [
            json.loads((directory / f"{eid}.json").read_text(encoding="utf-8")) for eid in order
        ]
    else:
        directory = None
        order = []
        entries = json.loads(path.read_text(encoding="utf-8"))
    items = CAT.inventory_items(root)

    converted, notes = 0, []
    for entry in entries:
        for task in entry.get("tasks") or []:
            refs = task.get("code_refs")
            if not isinstance(refs, list):
                continue
            out, changed = [], False
            for ref in refs:
                new = names_for(items, ref, notes)
                if new is None:
                    out.append(ref)
                    continue
                converted += 1
                changed = True
                print(f"{ref} -> {', '.join(new)}")
                out += new
            if changed:
                task["code_refs"] = list(dict.fromkeys(out))

    for note in notes:
        print(note)
    verb = "could be converted" if args.check else "converted"
    print(f"refs_to_names {args.area}: {converted} reference(s) {verb}")
    if args.check:
        return 1 if converted else 0
    if converted:
        if split:
            for eid, entry in zip(order, entries):
                (directory / f"{eid}.json").write_text(
                    json.dumps(entry, indent=2, ensure_ascii=False) + "\n",
                    encoding="utf-8",
                    newline="",
                )
            print(f"the map of {args.area} is generated: run `python3 scripts/bp/bp_doc.py --write {args.area}`")
        else:
            with path.open("w", encoding="utf-8", newline="") as f:
                f.write(json.dumps(entries, indent=2, ensure_ascii=False) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
