"""T-4714: scripts/doc_citations.py refuses a page whose quote is not in the artifact."""
import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "doc_citations.py"
spec = importlib.util.spec_from_file_location("doc_citations", SCRIPT)
dc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dc)


def make_repo(files):
    d = tempfile.TemporaryDirectory()
    root = Path(d.name)
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    for name, text in files.items():
        p = root / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
    return d, root


class DocCitationsTest(unittest.TestCase):
    def run_check(self, files, baseline=None):
        d, root = make_repo(files)
        self.addCleanup(d.cleanup)
        if baseline is not None:
            (root / "scripts").mkdir(exist_ok=True)
            (root / dc.BASELINE).write_text(json.dumps(baseline), encoding="utf-8")
        return dc.main(["--root", str(root)])

    ART = {"priv/x.json": '{"count": 1234}\n'}

    def test_value_not_in_artifact_is_refused(self):
        files = dict(self.ART, **{"docs/a.md": "The count is 9999 in `priv/x.json`.\n"})
        self.assertEqual(self.run_check(files), 3)

    def test_value_that_holds_passes(self):
        files = dict(self.ART, **{"docs/a.md": "The count is 1234 in `priv/x.json`.\n"})
        self.assertEqual(self.run_check(files), 0)

    def test_pointer_past_end_of_file_is_refused(self):
        files = {"lib/a.ex": "defmodule A do\nend\n", "docs/a.md": "See `lib/a.ex:40`.\n"}
        self.assertEqual(self.run_check(files), 3)

    def test_pointer_with_symbol_holds_and_fails(self):
        src = {"lib/a.ex": "defmodule A do\n  def run, do: 1\nend\n"}
        ok = dict(src, **{"docs/a.md": "`run` is at `lib/a.ex:2`.\n"})
        bad = dict(src, **{"docs/a.md": "`other_fn` is at `lib/a.ex:2`.\n"})
        self.assertEqual(self.run_check(ok), 0)
        self.assertEqual(self.run_check(bad), 3)

    def test_map_page_code_ref_checked(self):
        files = {"lib/a.ex": "x\n", "docs/bp/hr.json": json.dumps({"rows": [{"code_refs": ["lib/a.ex:9"]}]})}
        self.assertEqual(self.run_check(files), 3)

    def test_baseline_absorbs_known_claim_but_not_a_new_one(self):
        files = {"lib/a.ex": "x\n", "docs/a.md": "See `lib/a.ex:40`.\n"}
        self.assertEqual(self.run_check(files, {"docs/a.md": ["pointer:lib/a.ex:40"]}), 0)
        files["docs/a.md"] += "And `lib/a.ex:41`.\n"
        self.assertEqual(self.run_check(files, {"docs/a.md": ["pointer:lib/a.ex:40"]}), 3)

    def test_dated_status_reports_are_not_read(self):
        # T-5422: a report under docs/status/ describes the tree of its date; a later move of the
        # code it cites is not a red. The same claim on any other page still is.
        stale = "See `lib/a.ex:40`. The count is 9999 in `priv/x.json`.\n"
        files = dict(self.ART, **{"lib/a.ex": "x\n", "docs/status/report-2026-01-01.md": stale})
        self.assertEqual(self.run_check(files), 0)
        files["docs/a.md"] = stale
        self.assertEqual(self.run_check(files), 3)


if __name__ == "__main__":
    unittest.main()
