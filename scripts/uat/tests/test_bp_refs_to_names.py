"""T-4612: code references of the BP map by NAME (`path::NAME`): check_catalog.py reads them and
scripts/bp/refs_to_names.py converts `path:LINE` to them. Runs on a small fake checkout."""
from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[2]


def load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


CAT = load("check_catalog_refs_test", SCRIPTS / "uat" / "check_catalog.py")

ROUTER = "lib/letflow/modules/hr/router.ex"
ROUTER_SRC = """defmodule X do
  # helper line before the first route
  authz_get "/employees", :HrAccess do
    :ok
  end

  authz_post "/employees", :HrAccess do
    :ok
  end
end
"""
ROUTES = "web/src/modules/hr/hrRoutes.tsx"
ROUTES_SRC = """const routes = [
  ...['hr/a', 'hr/b'].map((p) => ({ element: <SharedPage /> })),
  { path: 'hr/c', element: <SharedPage /> },
];
"""
GET = ROUTER + "::GET /api/v1/modules/hr/employees"
POST = ROUTER + "::POST /api/v1/modules/hr/employees"


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        for path, text in ((ROUTER, ROUTER_SRC), (ROUTES, ROUTES_SRC)):
            f = self.root / path
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text, encoding="utf-8")
        (self.root / "docs/bp").mkdir(parents=True)

    def write_map(self, refs):
        data = [{"id": "BP-HR-01", "tasks": [{"code_refs": refs}], "note": "see %s:3" % ROUTER}]
        path = self.root / "docs/bp/hr.json"
        path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        return path


class CheckCatalogNameForm(Base):
    def items(self):
        return {i["name"]: i for i in CAT.INV.inventory(self.root, "hr")}

    def test_a_name_that_one_item_carries_resolves(self):
        self.assertIsNone(CAT.check_ref(self.root, GET))

    def test_an_alias_resolves(self):
        self.assertIsNone(CAT.check_ref(self.root, ROUTES + "::hr/c"))

    def test_an_unknown_name_is_an_error(self):
        problem = CAT.check_ref(self.root, ROUTER + "::GET /nope")
        self.assertIn("names no inventory item", problem)

    def test_a_name_that_two_items_carry_is_an_error(self):
        problem = CAT.check_ref(self.root, ROUTES + "::SharedPage")
        self.assertIn("names 3 inventory items", problem)

    def test_a_missing_file_is_an_error(self):
        self.assertIn("file does not exist", CAT.check_ref(self.root, "lib/nope.ex::x"))

    def test_a_name_covers_its_item_and_no_other(self):
        entries = [{"tasks": [{"code_refs": [GET]}]}]
        items = self.items()
        self.assertTrue(CAT.covers(items["GET /api/v1/modules/hr/employees"], entries))
        self.assertFalse(CAT.covers(items["POST /api/v1/modules/hr/employees"], entries))

    def test_a_name_of_another_file_does_not_cover(self):
        entries = [{"tasks": [{"code_refs": [ROUTES + "::GET /api/v1/modules/hr/employees"]}]}]
        self.assertFalse(CAT.covers(self.items()["GET /api/v1/modules/hr/employees"], entries))

    def test_an_orphan_row_takes_a_name_or_a_line_but_not_a_bare_file(self):
        (self.root / "docs/bp/orphans-hr.md").write_text(
            "| function | file:line | what it does | history | why it exists | proposed action |\n"
            "|---|---|---|---|---|---|\n"
            f"| f | {GET} | x | x | x | remove |\n",
            encoding="utf-8",
        )
        errors: list[str] = []
        rows = CAT.parse_orphans(self.root, "hr", errors)
        self.assertEqual([], errors)
        self.assertEqual(3, rows[0]["_line"])
        (self.root / "docs/bp/orphans-hr.md").write_text(
            "| function | file:line | what it does | history | why it exists | proposed action |\n"
            "|---|---|---|---|---|---|\n"
            f"| f | {ROUTES} | x | x | x | remove |\n",
            encoding="utf-8",
        )
        errors = []
        self.assertEqual([], CAT.parse_orphans(self.root, "hr", errors))
        self.assertEqual(1, len(errors))


class RefsToNames(Base):
    def run_tool(self, *args):
        tool = load("refs_to_names_test", SCRIPTS / "bp" / "refs_to_names.py")
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = tool.main(["hr", "--root", str(self.root), *args])
        return code, out.getvalue()

    def refs(self, path):
        return json.loads(path.read_text(encoding="utf-8"))[0]["tasks"][0]["code_refs"]

    def test_converts_the_lines_inside_an_item_and_keeps_the_rest(self):
        path = self.write_map([ROUTER + ":3", ROUTER + ":4", ROUTER + ":8", ROUTER + ":2"])
        code, _ = self.run_tool()
        self.assertEqual(0, code)
        self.assertEqual([GET, POST, ROUTER + ":2"], self.refs(path))
        self.assertIn("see %s:3" % ROUTER, path.read_text(encoding="utf-8"))

    def test_is_idempotent(self):
        path = self.write_map([ROUTER + ":3"])
        self.run_tool()
        once = path.read_bytes()
        code, out = self.run_tool()
        self.assertEqual((0, once), (code, path.read_bytes()))
        self.assertIn("0 reference(s)", out)

    def test_check_exits_1_and_writes_nothing(self):
        path = self.write_map([ROUTER + ":3"])
        before = path.read_bytes()
        code, out = self.run_tool("--check")
        self.assertEqual((1, before), (code, path.read_bytes()))
        self.assertIn(f"{ROUTER}:3 -> {GET}", out)

    def test_check_exits_0_when_only_unconvertible_lines_are_left(self):
        self.write_map([GET, ROUTER + ":2"])
        code, _ = self.run_tool("--check")
        self.assertEqual(0, code)

    def test_every_item_of_a_shared_line_keeps_its_cover(self):
        path = self.write_map([ROUTES + ":2"])
        self.run_tool()
        self.assertEqual(
            [ROUTES + "::hr/a -> SharedPage", ROUTES + "::hr/b -> SharedPage"], self.refs(path)
        )

    def test_an_ambiguous_name_keeps_the_line_and_is_printed(self):
        (self.root / ROUTER).write_text(
            ROUTER_SRC.replace('authz_post "/employees"', 'authz_get "/employees"'), encoding="utf-8"
        )
        path = self.write_map([ROUTER + ":3"])
        code, out = self.run_tool()
        self.assertEqual(0, code)
        self.assertEqual([ROUTER + ":3"], self.refs(path))
        self.assertIn("ambiguous", out)
        self.assertEqual(0, self.run_tool("--check")[0])


if __name__ == "__main__":
    unittest.main()
