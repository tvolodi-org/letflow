"""T-2543: the chain coverage rule of check_catalog.py (every SEC file in exactly one release-candidate chain).

T-3330: the security registry is one fragment per area (rc-sec-<area>.json), so that two area tasks never edit
the same file; rc-sss stays one file.
"""
import importlib.util
import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

UAT = Path(__file__).resolve().parents[1]
ROOT = UAT.parents[1]
CHAIN_DIR = ROOT / "test/uat/chains"
sys.path.insert(0, str(UAT))

import check_processes  # noqa: E402
import runner  # noqa: E402

_SPEC = importlib.util.spec_from_file_location("check_catalog", UAT / "check_catalog.py")
cc = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(cc)


def run_rule(sec, chains, ids=None):
    with tempfile.TemporaryDirectory() as d:
        root = Path(d)
        (root / "test/uat/processes").mkdir(parents=True)
        (root / "test/uat/chains").mkdir(parents=True)
        for s in sec:
            (root / "test/uat/processes" / f"{s}.json").write_text("{}")
        for name, entries in chains.items():
            doc = {"id": (ids or {}).get(name, name), "processes": entries}
            (root / "test/uat/chains" / f"{name}.json").write_text(json.dumps(doc))
        errors = []
        cc.check_chain_coverage(root, errors)
        return errors


class ChainCoverage(unittest.TestCase):
    def test_ok_with_string_and_object_entries_over_several_fragments(self):
        self.assertEqual(run_rule(["SEC-A-01-x", "SEC-A-02-y", "SEC-B-B-01-z", "SEC-C-01"],
                                  {"rc-sss": ["SEC-C-01"], "rc-sec-a": ["SEC-A-01", {"process": "SEC-A-02"}],
                                   "rc-sec-b-b": [{"process": "SEC-B-B-01"}]}), [])

    def test_missing_names_the_fragment_to_edit(self):
        errs = run_rule(["SEC-A-01-x", "SEC-A-02-y"], {"rc-sec-a": ["SEC-A-01"]})
        self.assertEqual(len(errs), 1)
        self.assertIn("SEC-A-02-y.json", errs[0])
        self.assertIn("rc-sec-a.json", errs[0])

    def test_files_and_no_chain_at_all(self):
        errs = run_rule(["SEC-A-01-x"], {})
        self.assertEqual(len(errs), 1)
        self.assertIn("SEC-A-01-x.json: listed in no", errs[0])

    def test_duplicate_over_rc_sss_and_a_fragment(self):
        errs = run_rule(["SEC-A-01-x"], {"rc-sss": ["SEC-A-01"], "rc-sec-a": [{"process": "SEC-A-01"}]})
        self.assertEqual(len(errs), 1)
        self.assertIn("more than once", errs[0])

    def test_duplicate_inside_one_fragment(self):
        errs = run_rule(["SEC-A-01-x"], {"rc-sec-a": ["SEC-A-01", "SEC-A-01-x"]})
        self.assertEqual(len(errs), 1)
        self.assertIn("more than once", errs[0])

    def test_unknown_entry(self):
        errs = run_rule(["SEC-A-01-x"], {"rc-sec-a": ["SEC-A-01", "SEC-A-09"]})
        self.assertEqual(len(errs), 1)
        self.assertIn("SEC-A-09", errs[0])

    def test_entry_of_another_area_in_a_fragment(self):
        errs = run_rule(["SEC-A-01-x", "SEC-B-01-y"], {"rc-sec-a": ["SEC-A-01", "SEC-B-01"]})
        self.assertEqual(len(errs), 1)
        self.assertIn("rc-sec-a.json", errs[0])
        self.assertIn("rc-sec-b.json", errs[0])

    def test_fragment_id_must_be_its_file_name(self):
        errs = run_rule(["SEC-A-01-x"], {"rc-sec-a": ["SEC-A-01"]}, ids={"rc-sec-a": "rc-sec"})
        self.assertEqual(len(errs), 1)
        self.assertIn("id", errs[0])

    def test_the_old_single_registry_is_refused(self):
        errs = run_rule(["SEC-A-01-x"], {"rc-sec-a": ["SEC-A-01"], "rc-sec": []})
        self.assertEqual(len(errs), 1)
        self.assertIn("test/uat/chains/rc-sec.json", errs[0])
        self.assertIn("rc-sec-<area>.json", errs[0])


def fragments():
    return sorted(CHAIN_DIR.glob("rc-sec-*.json"))


class ProductTree(unittest.TestCase):
    def test_every_sec_file_is_listed_in_exactly_one_chain(self):
        errors = []
        cc.check_chain_coverage(ROOT, errors)
        self.assertEqual(errors, [])
        self.assertFalse((CHAIN_DIR / "rc-sec.json").exists())

    def test_the_areas_of_the_old_registry_each_have_a_fragment(self):
        areas = ("assets", "id", "maintenance", "master", "mes", "old", "procurement", "stock")
        self.assertLessEqual({f"rc-sec-{a}" for a in areas}, {f.stem for f in fragments()})

    def test_every_fragment_plays_the_way_the_one_registry_did(self):
        """Same header for the runner (tenant, actors, cleanup per process, nothing passed between processes),
        so a process meets the same run as inside the old single chain; and it loads and passes the static check."""
        users = {"admin": "qoimeks-qa2-admin", "storekeeper": "qoimeks-qa2-storekeeper"}
        self.assertTrue(fragments())
        for path in fragments():
            with self.subTest(fragment=path.name):
                chain = json.loads(path.read_text(encoding="utf-8"))
                try:
                    runner.load_chain(path)
                except runner.AllBlocked:  # the maintenance and procurement processes are blocked_by today
                    pass
                self.assertEqual(chain["cleanup"], "per_process")
                self.assertEqual(chain["tenant"], "qoimeks-qa2")
                self.assertEqual(chain["actors"], users)
                self.assertEqual(chain["dry_run"], {"tenant": "qoimeks-qa2", "actors": users, "inputs": {}})
                self.assertEqual(chain["pass"], {})
                self.assertTrue(all(e["dry_run"] is True for e in chain["processes"]))
                area = path.stem[len("rc-sec-"):].upper()
                for entry in chain["processes"]:
                    self.assertRegex(entry["process"], rf"^SEC-{area}-\d+$")
                self.assertEqual(check_processes.check_files([path], root=ROOT, strict=True), [])


def git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args],
                          capture_output=True, text=True, timeout=60)


class TwoAreaTasks(unittest.TestCase):
    """Two branches cut from one base each register a scenario of their own area."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)
        shutil.copytree(CHAIN_DIR, self.repo / "test/uat/chains")
        self.ok("init", "-q", "-b", "main")
        self.ok("add", "-A")
        self.ok("commit", "-q", "-m", "base")
        self.ok("update-ref", "refs/remotes/origin/main", "HEAD")

    def ok(self, *args):
        done = git(self.repo, *args)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        return done.stdout

    def register(self, branch, area, process):
        self.ok("checkout", "-q", "-b", branch, "main")
        path = self.repo / "test/uat/chains" / f"rc-sec-{area}.json"
        if path.is_file():
            doc = json.loads(path.read_text(encoding="utf-8"))
        else:  # a new area starts its own fragment
            doc = {"id": path.stem, "processes": []}
        doc["processes"].append({"process": process, "dry_run": True})
        path.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")
        processes = self.repo / "test/uat/processes"
        processes.mkdir(exist_ok=True)  # git drops an empty directory at a checkout
        (processes / f"{process}.json").write_text("{}")
        self.ok("add", "-A")
        self.ok("commit", "-q", "-m", branch)
        return path

    def merge_both(self):
        self.ok("checkout", "-q", "main")
        self.ok("merge", "-q", "--no-ff", "-m", "first", "first")
        self.ok("merge", "-q", "--no-ff", "-m", "second", "second")

    def listed(self, area):
        doc = json.loads((self.repo / "test/uat/chains" / f"rc-sec-{area}.json").read_text(encoding="utf-8"))
        return [e["process"] for e in doc["processes"]]

    def test_two_existing_areas_merge_without_a_conflict(self):
        self.register("first", "stock", "SEC-STOCK-90")
        self.register("second", "assets", "SEC-ASSETS-90")
        self.merge_both()
        self.assertEqual(self.listed("stock")[-1], "SEC-STOCK-90")
        self.assertEqual(self.listed("assets")[-1], "SEC-ASSETS-90")

    def test_two_new_areas_merge_without_a_conflict(self):
        self.register("first", "alpha", "SEC-ALPHA-90")
        self.register("second", "beta", "SEC-BETA-90")
        self.merge_both()
        self.assertEqual(self.listed("alpha"), ["SEC-ALPHA-90"])
        self.assertEqual(self.listed("beta"), ["SEC-BETA-90"])

    def test_registering_a_scenario_changes_only_that_areas_chain(self):
        path = self.register("first", "stock", "SEC-STOCK-90")
        changed = [f.relative_to(self.repo).as_posix() for f in runner.changed_files(self.repo)]
        self.assertEqual(changed, [path.relative_to(self.repo).as_posix(), "test/uat/processes/SEC-STOCK-90.json"])
        self.assertEqual([p for p in self.listed("stock") if not p.startswith("SEC-STOCK-")], [])


if __name__ == "__main__":
    unittest.main()


def run_platform(files, entries):
    with tempfile.TemporaryDirectory() as d:
        root = Path(d)
        (root / "test/uat/processes").mkdir(parents=True)
        (root / "test/uat/chains").mkdir(parents=True)
        for s in files:
            (root / "test/uat/processes" / f"{s}.json").write_text("{}")
        (root / "test/uat/chains/rc-platform.json").write_text(json.dumps({"id": "rc-platform", "processes": entries}))
        errors = []
        cc.check_platform_chain(root, errors)
        return errors


class PlatformChain(unittest.TestCase):
    def test_listed_by_id_prefix_or_object_is_ok(self):
        self.assertEqual(run_platform(["BP-PLATFORM-01-a", "BP-PLATFORM-02-b", "BP-PLATFORM-03"],
                                      ["BP-PLATFORM-01", {"process": "BP-PLATFORM-02-b"}, "BP-PLATFORM-03"]), [])

    def test_a_lost_file_fails_and_names_the_chain(self):
        errs = run_platform(["BP-PLATFORM-01-a", "BP-PLATFORM-02-b"], ["BP-PLATFORM-01"])
        self.assertEqual(len(errs), 1)
        self.assertIn("BP-PLATFORM-02-b.json", errs[0])
        self.assertIn("rc-platform.json", errs[0])

    def test_exempt_name_passes_and_the_real_tree_is_clean(self):
        self.assertEqual(run_platform(["BP-PLATFORM-02-self-service-signup"], []), [])
        errors = []
        cc.check_platform_chain(ROOT, errors)
        self.assertEqual(errors, [])
