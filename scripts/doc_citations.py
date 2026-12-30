#!/usr/bin/env python3
"""Whole-corpus check of the citations of the doc pages, run in CI on the MERGED tree (T-4714).

Why: the host check of the change lane reads only the pages of a diff. A merge can change an
artifact (docs/bp/hr.json, priv/modules/hr/access.json) that a page the branch never touched
quotes, and nothing between the merge and main read the whole set (fb32a6f6 reached main with
7 claims false on the merged tree). This script reads EVERY doc page against the checked-out
tree; it needs no postgres and no mix and runs in seconds.

Pages read: tracked `*.md` under docs/, .claude/agents/ and the root, and the map pages
`docs/bp/*.json` (their `code_refs`). NOT read: `docs/status/` - a dated report describes the tree
of its date (T-5422).

Claims (the rules of the team's host check, in the compact form the product carries):
  * POINTER  `path:LINE` or `path:A-B` in backticks: the file is in the tree (a bare file name
    or a tail of a path resolves when exactly one tracked file ends with it), every line named
    is inside it, and when the same sentence (the line of the page) names a symbol in another
    backtick span, that symbol is found within WINDOW lines of the pointer;
  * NAME     `path::NAME`: the file is in the tree and holds NAME;
  * VALUE    a line (or table row) of a page that names an artifact (`*.json`, `*.txt`, `*.csv`,
    `*.log`, `*.jsonl` that is a tracked file) and quotes numbers of three digits or more: each
    number must be found in the artifact.

BASELINE. The trunk already carries stale claims. `scripts/doc_citations_baseline.json` lists the
keys of the claims known to be stale ({page: [key, ...]}); only a claim OUTSIDE the baseline is
a refusal, and a baseline entry that now holds is reported (and refused with --strict-baseline,
so the list can only shrink). `--write-baseline` rewrites it from the checked-out tree.

Exit: 0 = every claim holds or is in the baseline, 3 = a new claim does not hold, 2 = usage.
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

WINDOW = 3
BASELINE = "scripts/doc_citations_baseline.json"
ARTIFACT_SUFFIX = (".json", ".jsonl", ".txt", ".csv", ".log")
DOC_PREFIXES = ("docs/", ".claude/agents/")
# Dated reports describe the tree of their date and are not rewritten when the code moves (T-5422).
SKIP_PREFIXES = ("docs/status/",)

SPAN = re.compile(r"`([^`\n]+)`")
POINTER = re.compile(r"^(?P<path>[A-Za-z0-9_][A-Za-z0-9_./-]*\.[A-Za-z0-9]{1,10}):(?P<a>\d+)(?:-(?P<b>\d+))?$")
NAMED = re.compile(r"^(?P<path>[A-Za-z0-9_][A-Za-z0-9_./-]*\.[A-Za-z0-9]{1,10})::(?P<name>[A-Za-z_@][A-Za-z0-9_.?!]*)$")
NUMBER = re.compile(r"(?<![A-Za-z0-9_.\-/#:])\d{3,}(?![\dA-Za-z_])")
IDENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")


def git_files(root: Path) -> list[str]:
    out = subprocess.run(["git", "-C", str(root), "ls-files", "-co", "--exclude-standard"],
                         capture_output=True, text=True, check=True).stdout
    return [f for f in out.splitlines() if f]


class Tree:
    def __init__(self, root: Path, files: list[str]):
        self.root = root
        self.files = set(files)
        self._tails: dict[str, list[str]] = {}
        for f in files:
            parts = f.split("/")
            for i in range(len(parts)):
                self._tails.setdefault("/".join(parts[i:]), []).append(f)
        self._cache: dict[str, list[str] | None] = {}

    def resolve(self, path: str) -> str | None:
        if path in self.files:
            return path
        hits = self._tails.get(path, [])
        return hits[0] if len(hits) == 1 else None

    def lines(self, path: str) -> list[str] | None:
        if path not in self._cache:
            try:
                self._cache[path] = (self.root / path).read_text(
                    encoding="utf-8", errors="replace").splitlines()
            except OSError:
                self._cache[path] = None
        return self._cache[path]


def is_page(path: str) -> bool:
    if path.startswith(SKIP_PREFIXES):
        return False
    if path.endswith(".md"):
        return path.startswith(DOC_PREFIXES) or "/" not in path
    return path.startswith("docs/bp/") and path.endswith(".json") and path.count("/") == 2


def page_lines(path: str, raw: str) -> list[str]:
    """Markdown as it is; a map page as one backticked pointer per `code_refs` entry."""
    if not path.endswith(".json"):
        return raw.splitlines()
    try:
        data = json.loads(raw)
    except ValueError:
        return []
    refs: list[str] = []

    def walk(node):
        if isinstance(node, dict):
            for k, v in node.items():
                if k == "code_refs" and isinstance(v, list):
                    refs.extend(x for x in v if isinstance(x, str))
                else:
                    walk(v)
        elif isinstance(node, list):
            for v in node:
                walk(v)

    walk(data)
    return [f"`{r}`" for r in refs]


def symbol_forms(span: str) -> list[str]:
    ids = IDENT.findall(span)
    if not ids:
        return []
    forms = [span.strip("()")]
    forms.append(ids[-1])
    return forms


def check_page(path: str, raw: str, tree: Tree) -> list[tuple[str, str]]:
    """-> [(key, text)] of the claims that do not hold."""
    bad: list[tuple[str, str]] = []
    for line in page_lines(path, raw):
        spans = SPAN.findall(line)
        if not spans:
            continue
        pointers = [s for s in spans if POINTER.match(s)]
        others = [s for s in spans if not POINTER.match(s) and not NAMED.match(s)]
        symbols = [s for s in others if not s.endswith(ARTIFACT_SUFFIX)
                   and not re.search(r"\.(?:ex|exs|ts|tsx|py|md|json|sh|yml|yaml|dart|css)$", s)
                   and symbol_forms(s) and IDENT.fullmatch(s.strip("()").split("/")[0].split(".")[-1])]
        for span in spans:
            m = POINTER.match(span)
            if m:
                f = tree.resolve(m["path"])
                if f is None:
                    bad.append((f"pointer:{span}", f"{span}: {m['path']} is not in the tree"))
                    continue
                content = tree.lines(f) or []
                a = int(m["a"])
                b = int(m["b"] or a)
                if a < 1 or b > len(content) or a > b:
                    bad.append((f"pointer:{span}", f"{span}: {f} has {len(content)} lines"))
                    continue
                if len(pointers) == 1 and len(symbols) == 1:
                    sym = symbols[0]
                    window = "\n".join(content[max(0, a - 1 - WINDOW):min(len(content), b + WINDOW)])
                    if not any(form and form in window for form in symbol_forms(sym)):
                        bad.append((f"pointer:{span}:{sym}", f"{span}: {f} holds no {sym} near the line"))
                continue
            n = NAMED.match(span)
            if n:
                f = tree.resolve(n["path"])
                content = tree.lines(f) if f else None
                last = n["name"].split(".")[-1].lstrip("@")
                if content is None:
                    bad.append((f"name:{span}", f"{span}: {n['path']} is not in the tree"))
                elif last not in "\n".join(content):
                    bad.append((f"name:{span}", f"{span}: {f} holds no {n['name']}"))
        arts = [s for s in spans if s.endswith(ARTIFACT_SUFFIX) and not POINTER.match(s)
                and tree.resolve(s)]
        if len(arts) == 1:
            art = tree.resolve(arts[0])
            body = "\n".join(tree.lines(art) or [])
            bare = NUMBER.sub(lambda mm: mm.group(0), line)
            text = SPAN.sub(" ", bare)
            for num in sorted(set(NUMBER.findall(text))):
                if num not in body:
                    bad.append((f"value:{arts[0]}:{num}", f"the value {num} is not in {arts[0]}"))
    return bad


def run(root: Path) -> dict[str, list[tuple[str, str]]]:
    files = git_files(root)
    tree = Tree(root, files)
    out: dict[str, list[tuple[str, str]]] = {}
    for f in sorted(files):
        if not is_page(f) or not (root / f).is_file():
            continue
        raw = (root / f).read_text(encoding="utf-8", errors="replace")
        bad = check_page(f, raw, tree)
        if bad:
            out[f] = bad
    return out


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--root", default=".")
    ap.add_argument("--baseline", default=None)
    ap.add_argument("--write-baseline", action="store_true")
    ap.add_argument("--strict-baseline", action="store_true",
                    help="also refuse a baseline entry that now holds (the list may only shrink)")
    args = ap.parse_args(argv)
    root = Path(args.root).resolve()
    base_path = Path(args.baseline) if args.baseline else root / BASELINE
    found = run(root)
    if args.write_baseline:
        data = {p: sorted({k for k, _ in v}) for p, v in sorted(found.items())}
        base_path.write_text(json.dumps(data, indent=1, sort_keys=True) + "\n", encoding="utf-8")
        print(f"doc_citations: baseline written: {sum(len(v) for v in data.values())} claim(s) "
              f"in {len(data)} page(s)")
        return 0
    try:
        baseline = json.loads(base_path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        baseline = {}
    new = [(p, k, t) for p, v in found.items() for k, t in v if k not in baseline.get(p, ())]
    stale = [(p, k) for p, ks in baseline.items() for k in ks
             if k not in {kk for kk, _ in found.get(p, [])}]
    total = sum(len(v) for v in found.values())
    pages = len([f for f in git_files(root) if is_page(f)])
    print(f"doc_citations: read {pages} page(s): {total} claim(s) do not hold, "
          f"{total - len(new)} of them in the baseline, {len(new)} new")
    if new:
        print("doc_citations: REFUSED: these claims do not hold on this tree (a page quotes what an "
              "artifact or a file no longer says): fix the page, or re-point it")
        for p, k, t in new:
            print(f"  {p}: {t}")
        return 3
    if stale and args.strict_baseline:
        print("doc_citations: REFUSED: baseline entries that now hold (remove them: "
              "python3 scripts/doc_citations.py --write-baseline):")
        for p, k in stale:
            print(f"  {p}: {k}")
        return 3
    if stale:
        print(f"doc_citations: note: {len(stale)} baseline entr(y/ies) now hold; shrink the baseline")
    print("doc_citations: OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
