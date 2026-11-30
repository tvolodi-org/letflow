"""Tests of the residue setup of the BP-PLATFORM-04 scenario file (T-3434): the plain actor qa2-admin must not make
the runner read the business documents of the platform tenant (it has no stock module: 404, "baseline unavailable");
the platform check watches the instances the scenario starts instead. No network, no model.

Run: python3 -B -m unittest -v scripts/uat/tests/test_bp_platform_04.py   (from the repository root)
"""

import json
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
import runner  # noqa: E402

FILE = HERE.parents[2] / "test" / "uat" / "processes" / "BP-PLATFORM-04-script-policy-process.json"
INSTANCES = ["${inst_reg}", "${inst_tight}", "${inst_reason}", "${inst_unknown}", "${inst_loose}"]


class Residue(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.process = json.loads(FILE.read_text(encoding="utf-8"))

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        plan = self.process["dry_run"]
        self.runner = runner.Runner(self.process, base_url=plan["actors"]["admin"]["base_url"],
                                    tenant=plan["tenant"], actors=plan["actors"], inputs=plan["inputs"],
                                    run_dir=tmp.name)

    def test_the_platform_tenant_gets_no_business_document_check(self):
        groups = {g["tenant"]: g for g in self.runner._residue_groups()}
        self.assertIn("bpm-default", groups)  # the registry check of the platform tenant stays
        self.assertFalse(groups["bpm-default"]["plain"])
        self.assertEqual(["admin"], groups["bpm-default"]["platform"])

    def test_the_platform_check_watches_every_instance_the_scenario_starts(self):
        self.assertEqual(INSTANCES, self.runner._platform_residue_watch()["instances"])
        saved = [name for step in self.process["steps"] for name in (step.get("save") or {})
                 if name.startswith("inst_")]
        self.assertEqual(INSTANCES, ["${%s}" % name for name in saved])


class Cleanup(unittest.TestCase):
    """T-3483: the scenario needs a fresh tenant per play (the platform call keys on tenant, setting and value for
    good), so it must purge the tenant it made, not only deactivate it."""

    @classmethod
    def setUpClass(cls):
        cls.cleanup = json.loads(FILE.read_text(encoding="utf-8"))["cleanup"]

    def test_the_tenant_of_the_run_is_deactivated_and_then_purged_as_the_last_two_steps(self):
        calls = [(s["do"]["api"], s["do"]["path"]) for s in self.cleanup[-2:]]
        self.assertEqual([("POST", "/api/v1/tenants/${slug}/deactivate"),
                          ("POST", "/api/v1/tenants/${slug}/purge")], calls)

    def test_a_refused_purge_fails_the_cleanup_and_names_only_the_slug_of_the_run(self):
        purge = self.cleanup[-1]
        self.assertEqual({"status": 200}, purge["expect"])
        self.assertEqual(["slug"], purge["requires"])


if __name__ == "__main__":
    unittest.main()
