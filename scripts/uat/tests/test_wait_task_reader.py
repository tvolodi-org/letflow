"""Tests of the wait_task step with a declared reader (T-4131): the step maps a pending task of the
inbox to its document by reading the instance, and a role that may not read an instance (a storekeeper
has no InstancesRead) names the actor whose read is used for that mapping.

The inbox read, the claim and the complete stay with the actor of the step: only the instance read moves.

Run: python3 -B -m unittest -v scripts/uat/tests/test_wait_task_reader.py   (from the repository root)
"""

import io
import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
import runner  # noqa: E402
from fakes import FakeServerCase  # noqa: E402

ROOT = HERE.parents[2]
USERS = {"admin": "adm", "storekeeper": "sk"}
INPUTS = {"item": "item-1", "place": "place-1", "org_unit": "ou-1", "responsible": "resp-1"}


def wait_step(sid, actor="storekeeper", reader=None):
    """A wait_task step of the actor; `reader` names the actor whose instance read maps the task."""
    spec = {"for_document": "${doc_id}", "step": "post", "within_s": 1}
    if reader is not None:
        spec["read_instance_as"] = reader
    return {"id": sid, "actor": actor, "do": {"wait_task": spec, "claim": True, "complete": {"body": {}}},
            "expect": {"status": 200}}


def process(*steps):
    """A receipt the storekeeper creates and issues, then the wait_task step under test."""
    create = {"id": "s1", "actor": "storekeeper", "do": {"api": "POST", "path": "/api/v1/modules/stock/documents",
                                                        "body": {"kind": "receipt", "org_unit_id": "${org_unit}",
                                                                 "location_id": "${place}", "responsible_id": "${responsible}",
                                                                 "lines": [{"catalog_item_id": "${item}",
                                                                            "catalog_uom_id": "uom-1",
                                                                            "quantity": "5"}]}},
              "expect": {"status": 201}, "save": {"doc_id": "$.id"}}
    issue = {"id": "s2", "actor": "storekeeper", "do": {"api": "POST", "path": "/api/v1/modules/stock/documents/${doc_id}/issue"},
             "expect": {"status": 200}}
    cleanup = {"id": "c1", "actor": "admin", "requires": ["doc_id"],
               "do": {"api": "POST", "path": "/api/v1/modules/stock/documents/${doc_id}/reverse",
                      "body": {"reason_code": "other", "reason_text": "UAT cleanup of the wait_task reader"}},
               "expect": {"status": 200}}
    close = {"id": "c2", "actor": "admin", "requires": ["doc_id"],
             "do": {"wait_task": {"for_document": "${doc_id}", "step": "reverse", "within_s": 1},
                    "claim": True, "complete": {"body": {}}},
             "expect": {"status": 200}}
    return {"id": "WAIT-READER", "steps": [create, issue] + list(steps), "cleanup": [cleanup, close]}


class DeclaredReader(FakeServerCase):
    """The instance read of a storekeeper is refused; an administrator may read it."""

    def setUp(self):
        super().setUp()
        self.state.instance_read_forbidden_roles = {"storekeeper"}

    def run_it(self, doc):
        out = io.StringIO()
        r = runner.Runner(doc, base_url=self.base, tenant="qoimeks-qa2", actors=USERS,
                          run_dir=self.run_dir, inputs=dict(INPUTS), poll_interval=0.01, out=out)
        code = r.run()
        return code, r

    def step_row(self, step_id):
        return next(x for x in self.lines() if x["phase"] == "step" and x["step"] == step_id)

    def reads_of(self, path_prefix):
        """Every read of that path with the actor that made it: [(path, who)]."""
        return [(c[1], c[2]) for c in self.state.log if c[0] == "GET" and c[1].startswith(path_prefix)]

    def calls_of_the_step(self, task_id):
        """The calls of the step that owns that task: everything up to (and including) its claim."""
        index = next(i for i, c in enumerate(self.state.log) if f"/tasks/{task_id}/" in c[1])
        return self.state.log[:index + 1]

    def test_the_declared_reader_maps_the_task_and_the_step_passes(self):
        code, _ = self.run_it(process(wait_step("s3", reader="admin")))
        self.assertEqual(code, 0, (self.run_dir / "summary.md").read_text())
        row = self.step_row("s3")
        self.assertEqual(row["verdict"], "pass")
        self.assertEqual(row["task_id"], "task-1")

    def test_the_instance_read_is_made_by_the_declared_reader(self):
        self.run_it(process(wait_step("s3", reader="admin")))
        reads = self.reads_of("/api/v1/instances/")
        self.assertTrue(reads)
        self.assertEqual({who for _, who in reads}, {"admin"})

    def test_the_inbox_the_claim_and_the_complete_stay_with_the_actor_of_the_step(self):
        self.run_it(process(wait_step("s3", reader="admin")))
        calls = self.calls_of_the_step("task-1")
        inbox = [(c[1], c[2]) for c in calls if c[0] == "GET" and c[1].startswith("/api/v1/tasks/inbox")]
        self.assertTrue(inbox)
        self.assertEqual({who for _, who in inbox}, {"storekeeper"})
        for action in ("claim", "complete"):
            made = [(c[1], c[2]) for c in self.state.log
                    if c[0] == "POST" and f"/tasks/task-1/{action}" in c[1]]
            self.assertTrue(made, action)
            self.assertEqual({who for _, who in made}, {"storekeeper"}, action)

    def test_without_the_field_the_step_reports_the_refused_instance_read(self):
        """The red of the bug: the storekeeper has no InstancesRead, so the mapping never happens."""
        code, _ = self.run_it(process(wait_step("s3")))
        self.assertEqual(code, 1)
        row = self.step_row("s3")
        self.assertEqual(row["verdict"], "error")
        self.assertIn("instance read answered 403", row["error"])
        self.assertEqual([c for c in self.state.log if "/tasks/task-1/" in c[1]], [])

    def test_the_field_is_validated(self):
        """A reader that is not a text is a usage error (exit 2), never a silent fallback."""
        step = wait_step("s3", reader="admin")
        step["do"]["wait_task"]["read_instance_as"] = "  "
        with self.assertRaises(runner.ConfigError):
            runner.validate_step(step, "s3")

    def test_a_reader_that_is_no_actor_of_the_run_is_reported(self):
        """A typo in the reader fails the run before the steps, never a silent fallback to the actor."""
        code, _ = self.run_it(process(wait_step("s3", reader="nobody")))
        self.assertEqual(code, 1)
        rows = [x for x in self.lines() if x.get("phase") == "tokens"]
        self.assertTrue(rows)
        self.assertIn("no user for actor 'nobody'", rows[0]["error"])


class ScenarioFiles(unittest.TestCase):
    """The scenario files of the tree: a wait_task step of a storekeeper names the reader that may
    read the instance (T-4131), and every reader named is an actor of its own scenario."""

    def processes(self):
        for file in sorted((ROOT / "test" / "uat" / "processes").glob("*.json")):
            yield file.name, json.loads(file.read_text(encoding="utf-8"))

    def test_a_storekeeper_wait_task_names_a_reader_of_its_scenario(self):
        for name, doc in self.processes():
            actors = set((doc.get("dry_run") or {}).get("actors") or {})
            for step in (doc.get("steps") or []) + (doc.get("cleanup") or []):
                spec = (step.get("do") or {}).get("wait_task")
                if not spec or step.get("actor") != "storekeeper":
                    continue
                reader = spec.get("read_instance_as")
                self.assertTrue(reader, f"{name}: the storekeeper step {step.get('id')} names no reader")
                if actors:
                    self.assertIn(reader, actors, f"{name}: the reader {reader} is no actor of the scenario")

    def test_every_named_reader_is_an_actor_of_its_scenario(self):
        for name, doc in self.processes():
            actors = set((doc.get("dry_run") or {}).get("actors") or {})
            for step in (doc.get("steps") or []) + (doc.get("cleanup") or []):
                spec = (step.get("do") or {}).get("wait_task")
                if not spec or not spec.get("read_instance_as"):
                    continue
                if actors:
                    self.assertIn(spec["read_instance_as"], actors, f"{name}: {step.get('id')}")


if __name__ == "__main__":
    unittest.main()
