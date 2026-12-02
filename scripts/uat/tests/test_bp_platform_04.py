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
INSTANCES = ["${inst_tight}", "${inst_again}", "${inst_reason}", "${inst_unknown}", "${inst_loose}"]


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


class NoTenantPerPlay(unittest.TestCase):
    """T-3504: a play creates no tenant. It runs on the fixed fixture tenant, which it never creates, retires or
    purges; the repeat of the same change proves that a fixed target can be played again."""

    FIXTURE = "/api/v1/tenants/uat-tmp-fixture"

    @classmethod
    def setUpClass(cls):
        cls.process = json.loads(FILE.read_text(encoding="utf-8"))
        cls.steps = cls.process["steps"] + cls.process["cleanup"]

    def test_the_merge_smoke_keeps_the_scenario_and_no_step_registers_a_tenant(self):
        for step in self.steps:
            call, body = step["do"], step["do"].get("body") or {}
            if call["api"] != "POST":
                continue
            self.assertNotIn(call["path"], ("/api/v1/tenants", "/api/v1/onboarding", "/admin/v1/tenants"), step["id"])
            self.assertNotIn("register", json.dumps([call["path"], body]), step["id"])
        self.assertNotIn("registration_definition", json.dumps(self.process))

    def test_the_only_tenant_the_steps_name_is_the_fixture_and_it_is_never_retired_or_purged(self):
        paths = [s["do"]["path"] for s in self.steps if s["do"]["path"].startswith("/api/v1/tenants")]
        self.assertEqual([self.FIXTURE], [p for p in paths if "${slug}" not in p])
        slugs = [s["save"]["slug"] for s in self.steps if "slug" in (s.get("save") or {})]
        self.assertEqual(["uat-tmp-fixture"], slugs)
        self.assertEqual([], [p for p in paths if p.endswith(("/deactivate", "/purge"))])

    def test_the_run_fails_when_the_fixture_is_absent(self):
        look_up = next(s for s in self.steps if s["id"] == "s2")
        self.assertEqual(200, look_up["expect"]["status"])
        self.assertEqual("$.id", look_up["save"]["tenant_id"])

    def test_the_same_change_is_asked_for_twice_and_both_must_complete(self):
        by_id = {s["id"]: s for s in self.steps}
        self.assertEqual(by_id["s4"]["do"]["body"], by_id["s9b"]["do"]["body"])
        self.assertEqual(201, by_id["s9b"]["expect"]["status"])
        self.assertEqual("COMPLETED", by_id["s9c"]["expect"]["json"]["$.status"])

    def test_the_fixture_is_left_with_the_kill_switch_off_and_solo_audit_not_allowed(self):
        left = {s["do"]["path"].rsplit("/", 1)[1]: s["do"]["body"] for s in self.process["cleanup"]
                if s["do"]["api"] == "PUT"}
        self.assertIs(False, left["kill-switch"]["on"])
        self.assertIs(False, left["solo-audited"]["allowed"])


if __name__ == "__main__":
    unittest.main()
