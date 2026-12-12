"""Tests of the BP-PLATFORM-01 scenario file, step A (T-2744): the expectations of the file judge a good answer as
good and a defective one (definition missing, not active, a service step without its function, a notify step
without its function, a registry without the entry) as failed. No network, no model: the answers are canned.

Run: python3 -B -m unittest -v scripts/uat/tests/test_bp_platform_01.py   (from the repository root)
"""

import io
import json
import re
import sys
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
import runner  # noqa: E402
from fakes import FakeServerCase  # noqa: E402

FILE = HERE.parents[2] / "test" / "uat" / "processes" / "BP-PLATFORM-01-register-tenant.json"
# The seeded registration definition of today (definition v3, T-3154): the realm gateway and the step that makes
# the realm sit between record_onboarding and bind_realm.
CALLS = {
    "validate": "tenant.validate",
    "derive_hostname": "tenant.derive_hostname",
    "create": "tenant.create",
    "provision": "tenant.provision",
    "record_lifecycle": "tenant.record_lifecycle",
    "record_onboarding": "tenant.record_onboarding",
    "provision_realm": "tenant.provision_realm_and_invite",
    "bind_realm": "tenant.bind_realm",
    "grant_first_admins": "tenant.grant_first_admins",
    "install_default_modules": "tenant.install_default_modules",
    "notify": "tenant.notify_admin",
}
V4 = ["start", "form_gate", "tenant_data", "validate", "derive_hostname", "create", "provision",
      "record_lifecycle", "record_onboarding", "realm_gate", "provision_realm", "bind_realm", "grant_first_admins",
      "install_default_modules", "notify_gate", "notify", "end"]
EDGES = [("start", "form_gate"), ("form_gate", "validate"), ("form_gate", "tenant_data"),
         ("tenant_data", "validate"), ("validate", "derive_hostname"), ("derive_hostname", "create"),
         ("create", "provision"), ("provision", "record_lifecycle"),
         ("record_lifecycle", "record_onboarding"), ("record_onboarding", "realm_gate"),
         ("realm_gate", "provision_realm"), ("realm_gate", "bind_realm"), ("provision_realm", "bind_realm"),
         ("bind_realm", "grant_first_admins"), ("grant_first_admins", "install_default_modules"),
         ("install_default_modules", "notify_gate"), ("notify_gate", "notify"), ("notify_gate", "end"),
         ("notify", "end")]
CONDITIONS = {("form_gate", "validate"): {"condition": "variables.slug != null"},
              ("form_gate", "tenant_data"): {"is_default": True},
              ("realm_gate", "provision_realm"): {"condition": "variables.provision_realm == true"},
              ("realm_gate", "bind_realm"): {"is_default": True},
              ("notify_gate", "notify"): {"condition": "variables.notify_admin == true"},
              ("notify_gate", "end"): {"is_default": True}}
FUNCTIONS = [
    "definition.promote",
    "definition.promote_check",
    "platform.validate_registration",
    "tenant.bind_realm",
    "tenant.create",
    "tenant.derive_hostname",
    "tenant.grant_first_admins",
    "tenant.install_default_modules",
    "tenant.notify_admin",
    "tenant.provision",
    "tenant.provision_realm_and_invite",
    "tenant.purge",
    "tenant.reactivate",
    "tenant.record_lifecycle",
    "tenant.record_onboarding",
    "tenant.set_script_policy",
    "tenant.suspend",
    "tenant.validate",
]


def definition():
    nodes = []
    for node_id in V4:
        if node_id in CALLS:
            nodes.append({"id": node_id, "node_type": "SERVICE_TASK",
                          "attributes": {"platform_call": {"function": CALLS[node_id]}}})
        else:
            kind = {"start": "START", "end": "END", "tenant_data": "HUMAN_TASK"}.get(
                node_id, "EXCLUSIVE_GATEWAY")
            nodes.append({"id": node_id, "node_type": kind})
    edges = [{"id": f"{s}-{t}", "source": s, "target": t, **CONDITIONS.get((s, t), {})} for s, t in EDGES]
    return {"id": "d1", "name": "platform.register_tenant", "version": "5", "status": "ACTIVE",
            "graph": {"nodes": nodes, "edges": edges}}


def node(doc, node_id):
    return next(n for n in doc["graph"]["nodes"] if n["id"] == node_id)


def registry():
    return {"items": [{"name": n, "inputs": [{"name": "x"}], "outputs": [{"name": "y"}]} for n in FUNCTIONS]}


# the compiled template catalogue of today (Letflow.NotificationTemplates.Registry)
TEMPLATES = {
    "asset_expiry_reminder": ["asset_name", "asset_code", "expiry_date", "responsible_name", "tenant_name"],
    "exam_assigned": ["exam_title", "candidate_name", "deadline", "tenant_name"],
    "exam_reminder": ["exam_title", "candidate_name", "deadline", "tenant_name"],
    "exam_result": ["exam_title", "candidate_name", "result_status", "score_percent", "tenant_name"],
    "password_reset_hint": ["user_name", "tenant_name"],
    "problem_report_status": ["user_name", "report_number", "status_text", "reply_text", "tenant_name"],
    "task_assigned": ["task_name", "process_name", "assignee_name", "due_date", "tenant_name"],
    "tenant_registered": ["tenant_name", "tenant_slug", "registered_by"],
}


def templates():
    return {"items": [{"template_key": k, "placeholders": list(v)} for k, v in sorted(TEMPLATES.items())]}


class StepA(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.process = json.loads(FILE.read_text())
        cls.steps = {s["id"]: s for s in cls.process["steps"]}

    def verdict(self, step_id, body, status=200):
        rows = runner.run_assertions(self.steps[step_id]["expect"], status, body)
        return all(r["ok"] for r in rows)

    def test_step_a_is_read_only(self):
        self.assertEqual(["A1", "A2", "A3a", "A3b", "A5", "A6"], list(self.steps)[:6])
        for sid in ("A1", "A2", "A3a", "A3b", "A5", "A6"):
            self.assertEqual("GET", self.steps[sid]["do"]["api"])
        self.assertIsNone(re.search(r"qoimeks-qa(?!2)", FILE.read_text()))
        self.assertEqual("bpm-default", self.process["dry_run"]["actors"]["admin"]["tenant"])
        self.assertIn("web/tests/e2e/pilot-register-tenant-qa.e2e.spec.ts", self.process["description"])
        self.assertNotIn("pilot-register-tenant-designer.e2e.spec.ts", self.process["description"])

    def test_a1_active_definition(self):
        self.assertTrue(self.verdict("A1", definition()))

    def test_a1_missing_or_not_active_fails(self):
        self.assertFalse(self.verdict("A1", {"error": "not_found"}, status=404))
        draft = definition()
        draft["status"] = "DRAFT"
        self.assertFalse(self.verdict("A1", draft))
        draft = definition()
        draft["version"] = "0"
        self.assertFalse(self.verdict("A1", draft))

    def test_a2_complete_graph(self):
        self.assertTrue(self.verdict("A2", definition()))

    def test_a2_the_order_of_the_lists_is_no_part_of_the_answer(self):
        """T-3294: the graph grew by a gateway and every index after it moved; a node is read by its id."""
        d = definition()
        d["graph"]["nodes"].reverse()
        d["graph"]["edges"].reverse()
        self.assertTrue(self.verdict("A2", d))

    def test_a2_service_step_without_function_fails(self):
        for node_id in CALLS:
            d = definition()
            node(d, node_id)["attributes"] = {}
            self.assertFalse(self.verdict("A2", d), node_id)

    def test_a2_notify_with_another_function_fails(self):
        d = definition()
        node(d, "notify")["attributes"]["platform_call"]["function"] = "tenant.provision"
        self.assertFalse(self.verdict("A2", d))

    def test_a2_a_missing_node_or_edge_fails(self):
        for node_id in V4:
            d = definition()
            d["graph"]["nodes"].remove(node(d, node_id))
            self.assertFalse(self.verdict("A2", d), node_id)
        for i in range(len(EDGES)):
            d = definition()
            del d["graph"]["edges"][i]
            self.assertFalse(self.verdict("A2", d), EDGES[i])

    def test_a2_the_realm_gateway_takes_the_provisioning_branch_on_its_variable(self):
        d = definition()
        edge = next(e for e in d["graph"]["edges"] if e["source"] == "realm_gate" and e["target"] == "provision_realm")
        edge["condition"] = "variables.provision_realm == false"
        self.assertFalse(self.verdict("A2", d))

    def test_no_step_reads_a_graph_or_a_step_log_by_position(self):
        text = FILE.read_text()
        self.assertEqual([], re.findall(r"(?:nodes|edges|steps)\[\d+\]", text))

    def test_a3_registry_and_template_options(self):
        self.assertTrue(self.verdict("A3a", registry()))
        self.assertTrue(self.verdict("A3b", templates()))
        self.assertFalse(self.verdict("A3a", {"items": []}))
        self.assertFalse(self.verdict("A3b", {"items": []}))
        t = templates()
        for item in t["items"]:
            if item["template_key"] == "tenant_registered":
                item["placeholders"] = []
        self.assertFalse(self.verdict("A3b", t))

    def test_a3a_names_the_functions_of_the_graph_and_not_a_position(self):
        """T-3105: the catalogue is compiled and grows; an assertion by position goes red for
        a reason that has nothing to do with the scenario (a new entry shifts every index)."""
        catalogue = registry()
        self.assertEqual(18, len(catalogue["items"]))  # the compiled catalogue of today
        self.assertTrue(self.verdict("A3a", catalogue))
        # the order of the catalogue is no part of the answer
        self.assertTrue(self.verdict("A3a", {"items": list(reversed(catalogue["items"]))}))
        # a catalogue without a function the graph calls is a defect
        without = {"items": [i for i in catalogue["items"] if i["name"] != "tenant.validate"]}
        self.assertFalse(self.verdict("A3a", without))
        # a function without inputs is a defect too
        no_inputs = {"items": [dict(i, inputs=[]) if i["name"] == "tenant.bind_realm" else i
                                for i in catalogue["items"]]}
        self.assertFalse(self.verdict("A3a", no_inputs))

    def test_a3b_names_the_template_key_and_not_a_position(self):
        """T-3105: the template catalogue is compiled too and grows the same way."""
        catalogue = templates()
        self.assertTrue(self.verdict("A3b", catalogue))
        self.assertTrue(self.verdict("A3b", {"items": list(reversed(catalogue["items"]))}))
        without = {"items": [i for i in catalogue["items"] if i["template_key"] != "tenant_registered"]}
        self.assertFalse(self.verdict("A3b", without))


class StepsBToH(unittest.TestCase):
    """T-2608: the start, the run, the step log, the mail, the retry, the designer edit, the rollback, the refusals."""

    @classmethod
    def setUpClass(cls):
        cls.process = json.loads(FILE.read_text())
        cls.steps = {s["id"]: s for s in cls.process["steps"]}
        cls.cleanup = {s["id"]: s for s in cls.process["cleanup"]}

    def verdict(self, step_id, body, status=200):
        rows = runner.run_assertions(self.steps[step_id]["expect"], status, body)
        return all(r["ok"] for r in rows)

    def log(self, nodes, results=None):
        rows = [{"node_id": n, "result": (results or {}).get(n, "completed"), "attempts": 1,
                 "started_at": "2026-11-25T00:00:00Z", "duration_ms": 5, "last_failure_kind": None}
                for n in nodes]
        return {"items": [], "steps": rows}

    # E1, G3: a start with the values given skips the form task, and provision_realm false takes
    # the default edge of the realm gateway
    DIRECT = [n for n in V4 if n not in ("provision_realm", "tenant_data")]
    DRAFT = ["start", "validate", "create", "provision", "bind_realm", "grant_first_admins", "notify"]
    FILED = DRAFT + ["notify_file", "end"]

    def test_the_steps_run_in_the_order_of_the_scenario(self):
        ids = list(self.steps)
        order = ["A1", "A2", "A3a", "A3b", "A5", "A6", "B0a", "B0b", "B0c", "B1n", "B1", "B1t", "B1f", "W1", "W1t", "W1f", "W1v", "W2", "W2t", "W2f", "W2v", "B1v", "B2", "B3", "C1", "C2", "C3", "C3r", "C4", "C5", "D1",
                 "D2", "D3", "D4", "M0", "M1", "M2", "M3", "M4", "M5", "D5", "E1", "E2", "E3", "E4", "F1", "F2", "F3", "F5", "F6", "F7", "F8", "F9", "F10", "G1", "G2",
                 "G3", "G4", "G5", "G6", "H1", "H2", "H3", "H4", "H5a", "H5", "H6"]
        self.assertEqual(order, ids)
        self.assertLess(ids.index("B0b"), ids.index("B1"))  # the allowed destination comes before the mail step

    def tenant_values(self, sid):
        do = self.steps[sid]["do"]
        return do["body"].get("initial_variables", do["body"])

    def test_only_throwaway_tenants_are_created_and_each_is_deactivated(self):
        slugs = set()
        for sid in ("B1f", "E1", "F6", "G3"):
            body = self.tenant_values(sid)
            self.assertTrue(body["slug"].startswith("uat-tmp-"), sid)
            self.assertTrue(body["hostname"].startswith(body["slug"]), sid)
            self.assertTrue(body["admin_email"].endswith("uat.letflow.internal"), sid)
            slugs.add(body["slug"])
        self.assertEqual(4, len(slugs))
        for i in (1, 2, 3, 4):
            c = next(c for c in self.process["cleanup"] if c["do"]["path"] == f"/api/v1/tenants/${{slug{i}}}/deactivate")
            self.assertEqual([f"slug{i}"], c["requires"])
        self.assertEqual("uat-tmp-${uuid2}", self.steps["E1"]["save"]["slug2"])
        self.assertEqual("uat-tmp-${uuid4}", self.steps["G3"]["save"]["slug4"])
        self.assertNotIn("qoimeks-client1", FILE.read_text())

    def test_t3210_each_deactivated_tenant_is_purged_right_after_and_only_that_one(self):
        ids = [c["id"] for c in self.process["cleanup"]]
        for cid in ("cw1", "cw2"):  # T-4272: the full-payload registrations are purged as well
            self.assertEqual(self.process["cleanup"][[c["id"] for c in self.process["cleanup"]].index(cid) + 1]["id"], cid + "p")
        for i, cid in zip((1, 2, 3, 4), ("c3", "c4", "c5", "c6")):
            purge = self.cleanup[cid + "p"]
            self.assertEqual(ids.index(cid) + 1, ids.index(cid + "p"))  # right after its deactivate
            self.assertEqual(("POST", f"/api/v1/tenants/${{slug{i}}}/purge"), (purge["do"]["api"], purge["do"]["path"]))
            self.assertEqual([f"slug{i}"], purge["requires"])  # skipped when the run made no such tenant
            self.assertEqual(200, purge["expect"]["status"])  # a refusal is a loud cleanup failure
        purges = [c for c in self.process["cleanup"] if c["do"]["path"].endswith("/purge")]
        self.assertEqual(6, len(purges))  # the six tenants of this run (T-4272: two full-payload ones), no sweep, no fixed name
        for c in purges:
            self.assertRegex(c["do"]["path"], r"^/api/v1/tenants/\$\{slug(?:[1-4]|_w[12])\}/purge$")

    def test_every_cleanup_step_is_conditional_on_what_the_run_made(self):
        for step in self.process["cleanup"]:
            self.assertTrue(step.get("requires"), step["id"])
        self.assertEqual(["rolled_back"], self.cleanup["c1"]["skip_if"])
        self.assertEqual({"definitions": ["platform.register_tenant"],
                          "instances": ["${instance_id1}", "${instance_id2}", "${instance_id3}", "${instance_id4}", "${instance_id_w1}", "${instance_id_w2}"]},
                         self.process["platform_residue"])

    def test_the_trap_steps_name_the_two_causes_and_are_bounded(self):
        for sid in ("B2", "B3"):
            self.assertEqual("${stuck_after_s}", self.steps[sid]["poll"]["within_s"])
        self.assertIn("did not arm", self.steps["B2"]["says"])
        self.assertIn("LETFLOW_START_PLATFORM_STEP_RUNNER", self.steps["B3"]["says"])
        self.assertEqual("60", self.process["defaults"]["stuck_after_s"])

    def test_c2_every_node_of_the_walk_completed(self):
        self.assertTrue(self.verdict("C2", self.log(V4)))
        self.assertTrue(self.verdict("C2", self.log(list(reversed(V4)))))  # a row is read by its node id
        self.assertFalse(self.verdict("C2", self.log(self.DIRECT)))  # no provision_realm row: the proof is not made

    def test_c2_a_missing_or_failed_step_fails(self):
        for node_id in V4[1:]:
            self.assertFalse(self.verdict("C2", self.log([n for n in V4 if n != node_id])), node_id)
        for node_id in V4[1:-1]:
            self.assertFalse(self.verdict("C2", self.log(V4, {node_id: "failed"})), node_id)
        self.assertFalse(self.verdict("C2", self.log(V4, {"notify": "running"})))

    def test_c1_the_instance_must_be_completed(self):
        self.assertTrue(self.verdict("C1", {"status": "COMPLETED"}))
        self.assertFalse(self.verdict("C1", {"status": "ACTIVE"}))
        self.assertFalse(self.verdict("B3", self.log(V4, {"validate": "running"})))
        self.assertTrue(self.verdict("B3", self.log(V4)))
        self.assertFalse(self.verdict("B2", {"steps": []}))

    def test_e3_a_refused_notice_is_a_warning_not_a_failed_step(self):
        # T-4343: the notice is not a required step; the step completes and the instance COMPLETES
        warned = self.log(self.DIRECT)
        next(r for r in warned["steps"] if r["node_id"] == "notify")["last_failure_kind"] = \
            "platform_call_notify_refused"
        self.assertTrue(self.verdict("E3", warned))
        # the warning is ON THE INSTANCE: a notify row without the code is refused
        self.assertFalse(self.verdict("E3", self.log(self.DIRECT)))
        failed = self.log(self.DIRECT, {"notify": "failed"})
        next(r for r in failed["steps"] if r["node_id"] == "notify")["last_failure_kind"] = \
            "platform_call_notify_refused"
        self.assertFalse(self.verdict("E3", failed))
        self.assertTrue(self.verdict("E2", {"status": "COMPLETED"}))
        self.assertFalse(self.verdict("E2", {"status": "ERROR"}))

    def test_f_the_edited_version_has_the_file_step_and_g_the_rollback_does_not(self):
        self.assertTrue(self.verdict("F8", self.log(self.FILED)))
        self.assertFalse(self.verdict("F8", self.log(V4)))
        self.assertTrue(self.verdict("G5", self.log(self.DIRECT)))
        self.assertFalse(self.verdict("G5", self.log(V4)))  # a second realm would be a defect of the file
        self.assertFalse(self.verdict("G5", self.log(self.FILED)))
        self.assertFalse(self.verdict("G5", self.log(self.DRAFT + ["end"])))

    def test_f1_the_draft_graph_is_the_shipped_one_plus_a_file_step_without_a_path(self):
        graph = self.steps["F1"]["do"]["body"]["graph"]
        ids = [n["id"] for n in graph["nodes"]]
        self.assertEqual(["start", "validate", "create", "provision", "bind_realm", "grant_first_admins", "notify",
                          "notify_file", "end"], ids)
        node = graph["nodes"][7]["attributes"]["notify"]
        self.assertEqual({"channel": "file", "file_name": "registration-notice"},
                         {k: node[k] for k in ("channel", "file_name")})
        self.assertNotIn("recipient", node)  # the channels are exclusive
        bad = self.steps["F3"]["do"]["body"]["graph"]["nodes"][7]["attributes"]["notify"]["file_name"]
        self.assertEqual("../x", bad)
        self.assertEqual([e["target"] for e in graph["edges"] if e["source"] == "notify"], ["notify_file"])
        # the product refuses the path-like name when the draft is SAVED: the refusal is the F3 step itself
        self.assertEqual([422], self.steps["F3"]["expect_refused"]["status"])
        self.assertEqual("notify_file_name_invalid", self.steps["F3"]["expect_refused"]["code"])
        self.assertNotIn("F4", self.steps)

    def test_the_rollback_is_one_call_to_the_version_a1_read(self):
        self.assertIn("$.version", self.steps["A1"]["save"].values())
        self.assertEqual("${version1}", self.steps["G1"]["do"]["body"]["target_version"])
        self.assertEqual("POST", self.steps["G1"]["do"]["api"])
        self.assertEqual("/api/v1/definitions/platform.register_tenant/rollback", self.steps["G1"]["do"]["path"])

    def test_the_allowed_destination_is_added_visibly_and_removed(self):
        self.assertEqual({"channel": "email", "destination": "uat.letflow.internal"}, self.steps["B0b"]["do"]["body"])
        self.assertEqual(["domain_added"], self.cleanup["c7"]["requires"])
        self.assertIn("destination=uat.letflow.internal", self.cleanup["c7"]["do"]["path"])
        self.assertEqual("DELETE", self.cleanup["c7"]["do"]["api"])

    def test_the_mail_steps_wait_for_the_subject_of_the_template(self):
        for sid, slug in (("D1", "slug1"), ("F9", "slug3"), ("G6", "slug4")):
            spec = self.steps[sid]["do"]["wait_mail"]
            self.assertEqual(f"Tenant ${{{slug}}} is registered", spec["subject"])
            self.assertTrue(spec["recipient"].endswith("@uat.letflow.internal"))
            runner.validate_step(self.steps[sid], sid)

    def test_h_the_company_user_is_refused_everywhere(self):
        for sid in ("H1", "H2", "H3", "H4", "H5", "H6"):
            self.assertEqual("storekeeper", self.steps[sid]["actor"])
            self.assertEqual([403, 404], self.steps[sid]["expect_refused"]["status"])
        self.assertEqual("qoimeks-qa2-storekeeper", self.process["dry_run"]["actors"]["storekeeper"])

    def test_h2_is_marked_as_a_refusal_probe(self):
        self.assertTrue(self.steps["H2"].get("refusal_probe"))
        self.assertEqual("/api/v1/tenants", self.steps["H2"]["do"]["path"])

    def test_b2_tells_a_missing_dispatch_row_from_a_pending_one(self):
        # a visit with no dispatch row: step is null and the log counts one attempt (merge_dispatch(step, nil))
        missing = {"steps": [{"node_id": "start", "result": "completed"},
                             {"node_id": "validate", "step": None, "result": "running", "attempts": 1}]}
        pending = {"steps": [{"node_id": "start", "result": "completed"},
                             {"node_id": "validate", "step": "tenant.validate", "result": "running", "attempts": 0}]}
        self.assertFalse(self.verdict("B2", missing))
        self.assertTrue(self.verdict("B2", pending))
        self.assertFalse(self.verdict("B3", pending))  # armed but never run: the runner is off

    def test_the_registrations_send_no_realm_and_the_unknown_realm_is_a_negative(self):
        # /onboarding probes a realm that is SENT; B1 sends none, so the process makes it (T-3154)
        for sid in ("B1", "F6", "E1", "G3"):
            self.assertNotIn("idp_realm_id", self.tenant_values(sid), sid)
            self.assertNotIn("realm_id", self.tenant_values(sid), sid)
        neg = self.steps["B1n"]
        self.assertEqual("/api/v1/onboarding", neg["do"]["path"])
        self.assertIn("idp_realm_id", neg["do"]["body"])
        self.assertEqual(422, neg["expect"]["status"])
        self.assertEqual("idp_realm_id", neg["expect"]["json"]["$.errors[0].field"])
        self.assertNotIn("save", neg)
        self.assertEqual("$.idp_realm_id", self.steps["C3r"]["save"]["realm1"])
        email = self.tenant_values("E1")["admin_email"]
        self.assertTrue(email.endswith("@refused.uat.letflow.internal"))
        self.assertNotIn("realm", self.process["inputs"])

    def test_one_run_makes_exactly_one_realm(self):
        """T-3155: every realm stays until infra's reaper removes it, so only the proof registration may ask the
        provisioner: the one onboarding call with an e-mail and no realm. E1 and G3 say provision_realm false,
        F6 runs the F draft, which has no provision step."""
        asking = [s["id"] for s in self.process["steps"]
                  if s["do"].get("path") == "/api/v1/onboarding" and "admin_email" in s["do"].get("body", {})
                  and "idp_realm_id" not in s["do"]["body"]]
        self.assertEqual(["F6"], asking)
        # the MENU route asks the provisioner through the FORM of the first task: no realm in it
        form = self.steps["B1f"]["do"]["body"]
        self.assertEqual(("POST", "/api/v1/tasks/${task_id1}/complete"),
                         (self.steps["B1f"]["do"]["api"], self.steps["B1f"]["do"]["path"]))
        self.assertNotIn("realm_id", form)
        self.assertTrue(form["admin_email"].endswith("uat.letflow.internal"))
        self.assertNotIn("provision_realm", [n["id"] for n in self.steps["F1"]["do"]["body"]["graph"]["nodes"]])
        for sid in ("E1", "G3"):
            do = self.steps[sid]["do"]
            self.assertEqual(("POST", "/api/v1/instances"), (do["api"], do["path"]), sid)
            self.assertEqual("platform.register_tenant", do["body"]["definition_name"])
            self.assertIs(False, do["body"]["initial_variables"]["provision_realm"])
            self.assertIs(True, do["body"]["initial_variables"]["notify_admin"])

    def test_the_realm_step_does_not_pass_on_a_null_or_a_foreign_realm(self):
        """T-3107 / T-3155: the realm must be there AND be the one of this tenant (t- + 20 hex of its id)."""
        tid = "0123abcd-4567-89ef-0123-456789abcdef"
        expect = runner.substitute(self.steps["C3r"]["expect"], {"tenant1_id": tid})
        ok = lambda realm: all(r["ok"] for r in runner.run_assertions(expect, 200, {"idp_realm_id": realm}))
        self.assertTrue(ok("t-0123abcd456789ef0123"))
        self.assertFalse(ok(None))
        self.assertFalse(ok("t-ffffffffffffffffffff"))
        self.assertFalse(ok("bpm-default"))
        self.assertEqual("$.id", self.steps["C3"]["save"]["tenant1_id"])
        self.assertNotIn("$.idp_realm_id", self.steps["C3"]["expect"]["json"])

    def test_the_new_administrator_signs_in_and_makes_one_stock_call(self):
        signin = self.steps["D3"]["do"]["first_signin"]
        self.assertEqual("${realm1}", signin["realm"])
        self.assertEqual("reg-${uuid1}@uat.letflow.internal", signin["recipient"])
        # the realm allows the tenant's own host only, never the QA address the runner defaults to
        self.assertEqual("https://${slug1}.${hostname_suffix}/", signin["redirect_uri"])
        self.assertTrue(self.tenant_values("B1f")["hostname"].endswith(".${hostname_suffix}"))
        self.assertEqual("letflow.qa.bizdala.com", self.process["defaults"]["hostname_suffix"])
        self.assertEqual("Your workspace account", signin["subject"])
        self.assertEqual("Your workspace account", self.steps["D2"]["do"]["wait_mail"]["subject"])
        self.assertEqual(["TENANT_ADMIN"], [self.steps["D4"]["expect"]["json"]["$.roles"]["contains"]])
        stock = [s["id"] for s in self.process["steps"] if "/modules/stock/" in str(s["do"].get("path"))]
        self.assertEqual(["D5"], stock)
        # an operator registration installs no module: the new administrator installs stock, dependencies first
        installed = [self.steps[f"M{n}"]["do"]["body"]["module_id"] for n in range(1, 6)]
        self.assertEqual(["org", "catalog_items", "codes", "locations", "stock"], installed)
        for sid in ("D4", "M1", "M5", "D5"):
            self.assertEqual("new_admin", self.steps[sid]["bearer"])
        self.assertEqual("new_admin", signin["as"])

    # T-4507: the four default modules of the NEW tenant, as the provisioner installs them
    # (lib/letflow/tenant_provisioner/config.ex, @default_modules).
    DEFAULT_MODULES = ["org", "locations", "catalog_items", "stock"]

    @staticmethod
    def modules_answer(module_ids):
        """The answer of GET /api/v1/me/modules: the ACTIVE modules of the tenant."""
        return {"installed_modules": [{"module_id": m, "version": "1.0.0"} for m in module_ids]}

    def test_the_module_list_of_the_new_tenant_is_read_after_the_sign_in(self):
        """T-4507: the module list of the NEW tenant is read (read-only) once its first administrator signed in,
        and the four default modules are named by their id."""
        step = self.steps["M0"]
        self.assertEqual(("GET", "/api/v1/me/modules"), (step["do"]["api"], step["do"]["path"]))
        self.assertNotIn("body", step["do"])  # a read-only step
        self.assertEqual("new_admin", step["bearer"])
        self.assertEqual(["realm1"], step["requires"])
        self.assertEqual(200, step["expect"]["status"])
        self.assertEqual({f"$.installed_modules[?module_id={m}].module_id": m for m in self.DEFAULT_MODULES},
                         step["expect"]["json"])
        # the read is polled: the first administrator signs in BEFORE the process reached its install step, so a
        # read that does not wait would be red for a timing reason and not for a missing module
        self.assertEqual({"within_s": 120, "interval_s": 5}, step["poll"])
        # the step runs after the sign-in (D3) and before the installs of the scenario (M1..M5)
        ids = list(self.steps)
        self.assertLess(ids.index("D4"), ids.index("M0"))
        self.assertLess(ids.index("M0"), ids.index("M1"))

    def test_the_default_module_check_waits_for_the_change_that_makes_it_true(self):
        """T-4507: the tenant of this scenario is registered from the OPERATOR route, so it has no lifecycle row
        and the platform step tenant.install_default_modules is a no-op: the four default modules are NOT there
        today, and no read of this tenant can be green. The step is therefore marked blocked_by (the runner does
        not run it, the leg stays green and no step behind it is hidden); the marker names the change it waits
        for, and it comes off with that change."""
        step = self.steps["M0"]
        marker = step["blocked_by"]
        self.assertIn("default modules", marker)
        self.assertIn("p1 task", marker)
        # the truth of today is named in the marker and in the step's own words
        for text in (marker, step["says"]):
            self.assertIn("no lifecycle row", text)
            self.assertIn("no-op", text)
        # the four are named by their id in the step's own words
        for module_id in self.DEFAULT_MODULES:
            self.assertIn(module_id, step["says"])

    def test_the_file_says_that_an_operator_registration_installs_no_default_module(self):
        """T-4507: the file must not state a mechanism the code does not implement. A tenant registered from the
        operator route carries no lifecycle row, so tenant.install_default_modules installs nothing and the new
        administrator installs the modules itself (the product's own test 'I2b no lifecycle row (operator
        routes): nothing is installed'). No step of the file may claim that the provisioner installed the four
        for THIS tenant."""
        for sid in ("M0", "M1", "M2", "M4", "M5"):
            says = self.steps[sid]["says"]
            self.assertNotIn("The provisioner installs the four default modules itself", says, sid)
        for sid in ("M1", "M2", "M4", "M5"):
            self.assertIn("NO default modules", self.steps[sid]["says"], sid)
        # the codes module is not one of the four default modules, so the new administrator installs it
        self.assertIn("NOT one of the four default modules", self.steps["M3"]["says"])

    def test_a_missing_default_module_fails_the_step_and_names_it(self):
        """The red proof: a tenant whose default install failed has no module (or fewer) in its list, and the
        step fails with the missing module named."""
        self.assertTrue(self.verdict("M0", self.modules_answer(self.DEFAULT_MODULES)))
        for gone in self.DEFAULT_MODULES:
            body = self.modules_answer([m for m in self.DEFAULT_MODULES if m != gone])
            rows = runner.run_assertions(self.steps["M0"]["expect"], 200, body)
            failed = [r for r in rows if not r["ok"]]
            self.assertEqual([f"$.installed_modules[?module_id={gone}].module_id"], [r["what"] for r in failed], gone)
            self.assertFalse(self.verdict("M0", body), gone)
        # a tenant with no module at all: every name is missing
        rows = runner.run_assertions(self.steps["M0"]["expect"], 200, self.modules_answer([]))
        self.assertEqual(4, len([r for r in rows if not r["ok"]]))
        self.assertFalse(self.verdict("M0", self.modules_answer([])))
        # the answer of another tenant's module list does not pass either
        self.assertFalse(self.verdict("M0", self.modules_answer(["codes", "assets"])))

    def test_the_cleanup_records_the_realm_of_the_proof_tenant(self):
        self.assertEqual({"tenant_id": "$.id"}, self.cleanup["c3"]["record_realm"])
        # T-3383: every other tenant of the run records the realm its answer shows (none for E1, F6, G3 today)
        recorded = {c["id"]: c["record_realm"] for c in self.process["cleanup"] if "record_realm" in c}
        self.assertEqual(["c3", "c4", "c5", "c6", "cw1", "cw2"], list(recorded))
        for sid in ("c4", "c5", "c6"):
            self.assertEqual({"realm": "$.idp_realm_id"}, recorded[sid])

    def test_the_description_names_the_setting_and_the_realm_budget(self):
        text = self.process["description"]
        self.assertIn("LETFLOW_PROVISIONER_CREATE_VIA_PROCESS=true", text)
        self.assertIn("exactly ONE realm per run", text)
        self.assertIn("LETFLOW_SEED_REGISTER_TENANT_V4", text)
        self.assertIn("file", self.steps["F8"]["says"])

    def test_a_non_finite_wait_time_is_refused(self):
        self.assertFalse(runner.wait_time_ok("1e400"))
        self.assertFalse(runner.wait_time_ok(float("inf")))
        self.assertTrue(runner.wait_time_ok("60"))

    def test_every_step_passes_the_runner_validation(self):
        for step in self.process["steps"] + self.process["cleanup"]:
            runner.validate_step(step, step["id"])


class Refuser(BaseHTTPRequestHandler):
    """A company tenant's API: every POST to the tenant registry is refused with 403 and recorded."""

    seen = []

    def do_GET(self):  # noqa: N802
        self.reply(200, {"status": "ok", "sha": "abc123"})

    def do_POST(self):  # noqa: N802
        type(self).seen.append(self.path)
        self.reply(403, {"error": "forbidden"})

    def reply(self, status, doc):
        data = json.dumps(doc).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


class H2IsPlayed(FakeServerCase):
    """T-2608 review: the create-gate must not swallow the refusal probe H2, and must still stop an ordinary create."""

    def setUp(self):
        super().setUp()
        self.handler = type("R", (Refuser,), {"seen": []})
        self.other = ThreadingHTTPServer(("127.0.0.1", 0), self.handler)
        threading.Thread(target=self.other.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True).start()
        self.addCleanup(self.other.server_close)
        self.addCleanup(self.other.shutdown)
        self.actors = {"storekeeper": {"user": "sk", "tenant": "qoimeks-qa2",
                                       "base_url": f"http://127.0.0.1:{self.other.server_address[1]}"}}

    def play(self, step):
        r = runner.Runner({"id": "H", "steps": [step]}, base_url=self.base, tenant="qoimeks-qa2", actors=self.actors,
                          run_dir=self.run_dir, inputs={}, poll_interval=0.01, out=io.StringIO())
        code = r.run()
        return code, next(x for x in self.lines() if x["phase"] == "step" and x["step"] == step["id"])

    def h2(self):
        process = json.loads(FILE.read_text())
        step = next(x for x in process["steps"] if x["id"] == "H2")
        step["do"]["body"]["slug"] = "uat-tmp-00000000"
        return step

    def test_the_marked_refusal_is_sent_and_recorded_as_a_pass(self):
        code, row = self.play(self.h2())
        self.assertEqual(["/api/v1/tenants"], self.handler.seen)
        self.assertEqual("pass", row["verdict"])
        self.assertEqual(0, code)

    def test_the_same_step_without_the_mark_is_stopped_by_the_gate(self):
        # T-2620: a step that expects a 4xx needs no flag; the same call expecting a 2xx is still guarded
        step = self.h2()
        del step["refusal_probe"]
        step.pop("expect_refused", None)
        step["expect"] = {"status": 201}
        code, row = self.play(step)
        self.assertEqual([], self.handler.seen)
        self.assertEqual("skipped", row["verdict"])


class BlockedSteps(H2IsPlayed):
    """PM answer 12:20 (D-195): a blocked_by step is never run, never a failure, never a pass."""

    def test_a_blocked_step_sends_nothing_and_is_reported_not_run(self):
        step = self.h2()
        del step["refusal_probe"]
        step["blocked_by"] = "T-2727 provisioner wiring"
        code, row = self.play(step)
        self.assertEqual([], self.handler.seen)
        self.assertEqual("blocked", row["verdict"])
        self.assertEqual("not run: blocked by T-2727 provisioner wiring", row["error"])
        self.assertEqual(0, code)
        summary = (self.run_dir / "summary.md").read_text()
        self.assertIn("steps not run (blocked_by): 1", summary)
        self.assertIn("1 steps NOT RUN", summary)

    def test_only_the_switch_gated_steps_and_the_browser_click_are_parked(self):
        """T-3302 parked the steps that need v4 or the menu route behind LETFLOW_SEED_REGISTER_TENANT_V4; T-3411
        switches it on for QA and lifts those markers (all of them, never some). The runner drives the API, it does
        not click: the browser check of the side menu entry stays parked for the frontend. The realm is made by the
        process, so C3r is a real step. T-4507 parks one more step, M0, and for a DIFFERENT reason: the check of
        the default modules of a new tenant waits for the change that makes a registered tenant get them."""
        process = json.loads(FILE.read_text())
        parked = {x["id"]: x["blocked_by"] for x in process["steps"] if x.get("blocked_by")}
        gated = ["A2", "A5", "B1", "B1t", "B1f", "B1v", "D2", "G5"]
        self.assertIn("OWNER: FRONTEND", parked.pop("A6"))
        # M0 waits for the product change, not for the seed switch
        m0 = parked.pop("M0")
        self.assertNotIn("LETFLOW_SEED_REGISTER_TENANT_V4", m0)
        self.assertIn("default modules", m0)
        self.assertIn(list(parked), ([], gated))
        for sid, why in parked.items():
            self.assertIn("LETFLOW_SEED_REGISTER_TENANT_V4", why, sid)

    def test_fresh_tenant_module_install_ends_active(self):
        """G14 finding: no shipped definition of a fresh tenant stays a draft; an empty install does not pass."""
        steps = {x["id"]: x for x in json.loads(FILE.read_text())["steps"]}
        c4, c5 = steps["C4"], steps["C5"]
        self.assertIn("status=draft", c4["do"]["path"])
        self.assertIn("name=platform.register_tenant", c4["do"]["path"])
        self.assertEqual({"absent": True}, c4["expect"]["json"]["$.items[0]"])
        self.assertIn("status=active", c5["do"]["path"])
        self.assertEqual("ACTIVE", c5["expect"]["json"]["$.items[0].status"])

    def test_blocked_by_and_refusal_probe_are_validated(self):
        base = {"id": "X", "actor": "admin", "do": {"api": "GET", "path": "/x"}}
        with self.assertRaises(runner.ConfigError):
            runner.validate_step({**base, "blocked_by": " "}, "X")
        with self.assertRaises(runner.ConfigError):
            runner.validate_step({**base, "refusal_probe": True}, "X")
        with self.assertRaises(runner.ConfigError):
            runner.validate_step({**base, "expect_refused": {}, "refusal_probe": "yes"}, "X")
        runner.validate_step({**base, "expect_refused": {}, "refusal_probe": True}, "X")


class BlockedNeverFails(H2IsPlayed):
    """T-2783: blocked steps never fail a run, a step that needs their value is blocked, not skipped."""

    def run_steps(self, steps, **extra):
        r = runner.Runner({"id": "H", "steps": steps, **extra}, base_url=self.base, tenant="qoimeks-qa2",
                          actors=self.actors, run_dir=self.run_dir, inputs={}, poll_interval=0.01,
                          out=io.StringIO())
        code = r.run()
        return code, {x["step"]: x for x in self.lines() if x["phase"] == "step"}

    def blocked(self):
        step = self.h2()
        del step["refusal_probe"]
        step.update(id="B", blocked_by="T-2727 provisioner wiring", save={"inst": "$.instance_id"})
        return step

    def needing(self, sid):
        step = self.h2()
        del step["refusal_probe"]
        step.update(id=sid, requires=["inst"])
        return step

    def test_a_step_needing_a_blocked_value_is_blocked_and_the_run_passes(self):
        code, rows = self.run_steps([self.blocked(), self.needing("N")])
        self.assertEqual("blocked", rows["B"]["verdict"])
        self.assertEqual("blocked", rows["N"]["verdict"])
        self.assertEqual("not run: blocked by T-2727 provisioner wiring", rows["N"]["error"])
        self.assertEqual([], self.handler.seen)
        self.assertEqual(0, code)

    def test_after_a_failure_a_blocked_step_stays_blocked_and_the_skip_names_the_failure(self):
        fail = self.h2()
        fail.update(id="X", expect={"status": 418})
        del fail["expect_refused"], fail["refusal_probe"]
        fail["do"] = {"api": "GET", "path": "/api/v1/definitions"}
        _, rows = self.run_steps([self.blocked(), fail, self.needing("N"), dict(self.h2(), id="S")])
        self.assertEqual("fail", rows["X"]["verdict"])
        self.assertEqual("blocked", rows["N"]["verdict"])
        self.assertEqual("skipped", rows["S"]["verdict"])
        self.assertIn("(X)", rows["S"]["error"])

    def test_the_residue_watch_ignores_an_instance_of_a_blocked_step(self):
        out = io.StringIO()
        r = runner.Runner({"id": "H", "steps": []}, base_url=self.base, tenant="t", actors={}, run_dir=self.run_dir,
                          inputs={}, poll_interval=0.01, out=out)
        r.blocked_saves["inst"] = "why"
        self.assertEqual([], r._watched_instances("t", {"instances": ["${inst}"]}))
        # a name never saved is skipped and said (T-2855), no longer fatal
        self.assertEqual([], r._watched_instances("t", {"instances": ["${other}"]}))
        self.assertIn("not saved: ${other}", out.getvalue())

    def test_the_scenario_keeps_no_document_check_on_the_platform_tenant(self):
        self.assertIs(False, json.loads(FILE.read_text())["residue_check"])


if __name__ == "__main__":
    unittest.main()


class PurgeRecorder(BaseHTTPRequestHandler):
    """T-3210: a platform API that records every POST and answers the purge with a switchable status."""

    seen = []
    purge_status = 200

    def do_GET(self):  # noqa: N802
        self.reply(200, {"status": "ok", "sha": "abc123", "items": []})

    def do_POST(self):  # noqa: N802
        type(self).seen.append(self.path)
        if self.path.endswith("/purge"):
            self.reply(type(self).purge_status, {"status": "deleted"} if type(self).purge_status == 200 else {"error": "not_eligible"})
        else:
            self.reply(200, {})

    def reply(self, status, doc):
        data = json.dumps(doc).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


class PurgeInCleanup(FakeServerCase):
    def setUp(self):
        super().setUp()
        self.handler = type("P", (PurgeRecorder,), {"seen": [], "purge_status": 200})
        self.other = ThreadingHTTPServer(("127.0.0.1", 0), self.handler)
        threading.Thread(target=self.other.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True).start()
        self.addCleanup(self.other.server_close)
        self.addCleanup(self.other.shutdown)
        self.actors = {"admin": {"user": "adm", "tenant": "qoimeks-qa2",
                                 "base_url": f"http://127.0.0.1:{self.other.server_address[1]}"}}

    def clean(self, inputs):
        process = json.loads(FILE.read_text())
        cleanup = [c for c in process["cleanup"] if c["id"] in ("c3", "c3p", "c4", "c4p")]
        r = runner.Runner({"id": "C", "steps": [], "cleanup": cleanup}, base_url=self.base, tenant="qoimeks-qa2",
                          actors=self.actors, run_dir=self.run_dir, inputs=inputs, poll_interval=0.01,
                          out=io.StringIO(), residue_check=False)
        return r.run()

    def test_the_created_tenant_is_deactivated_then_purged_and_a_foreign_one_never(self):
        code = self.clean({"slug1": "uat-tmp-aaaa", "slug2": "uat-tmp-bbbb"})
        self.assertEqual(0, code, (self.run_dir / "summary.md").read_text())
        self.assertEqual(["/api/v1/tenants/uat-tmp-aaaa/deactivate", "/api/v1/tenants/uat-tmp-aaaa/purge",
                          "/api/v1/tenants/uat-tmp-bbbb/deactivate", "/api/v1/tenants/uat-tmp-bbbb/purge"],
                         [p for p in self.handler.seen if "/tenants/" in p])
        self.assertFalse([p for p in self.handler.seen if "qoimeks" in p])

    def test_a_tenant_this_run_did_not_create_is_not_purged(self):
        code = self.clean({"slug1": "uat-tmp-aaaa"})  # slug2 never made: its steps are skipped
        self.assertEqual(0, code)
        purged = [p for p in self.handler.seen if p.endswith("/purge")]
        self.assertEqual(["/api/v1/tenants/uat-tmp-aaaa/purge"], purged)

    def test_a_refused_purge_fails_the_cleanup_loudly_with_the_tenant_name(self):
        self.handler.purge_status = 409
        code = self.clean({"slug1": "uat-tmp-aaaa"})
        self.assertNotEqual(0, code)
        verdicts = self.verdicts()
        self.assertEqual("fail", verdicts[("cleanup", "c3p")])
        text = json.dumps(self.lines())
        self.assertIn("uat-tmp-aaaa", text)
