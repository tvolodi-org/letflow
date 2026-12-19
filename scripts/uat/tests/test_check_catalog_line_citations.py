"""T-4703: a new `path:LINE` code citation in a doc page is refused in every doc tree (docs/bp and
docs/guides among them); `path::NAME` and the bare file path are accepted. Runs on a fake checkout."""
from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("check_catalog_line_citations_test", SCRIPTS / "uat" / "check_catalog.py")
CAT = importlib.util.module_from_spec(spec)
spec.loader.exec_module(CAT)


class LineCitationTests(unittest.TestCase):
    def check(self, rel: str, text: str) -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            f = root / rel
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text, encoding="utf-8")
            return CAT.line_citation_errors(root)

    def test_refused_in_docs_bp_and_docs_guides(self):
        for rel in ("docs/bp/backlog-sharpened-stock.md", "docs/guides/adding-an-application-module.md",
                    "docs/migration/x.md", "docs/bp/area.json"):
            errors = self.check(rel, "see `lib/letflow/modules/stock/router.ex:450` here\n")
            self.assertEqual(len(errors), 1, rel)
            self.assertIn("path::NAME", errors[0])
            self.assertIn("file path alone", errors[0])

    def test_name_form_and_file_only_are_accepted(self):
        text = ("`lib/letflow/modules/stock/router.ex::Letflow.Modules.Stock.Router` and "
                "`lib/letflow/modules/stock/router.ex`, http://host:8080, 127.0.0.1:4000, ratio 4.5:1\n")
        self.assertEqual(self.check("docs/guides/x.md", text), [])

    def test_catalog_inputs_the_check_parses_itself_are_not_read(self):
        # T-4748: docs/bp/<area>.json code_refs and docs/bp/orphans-*.md rows keep the line form the catalog check resolves
        ref = "lib/letflow/modules/stock/router.ex:9\n"
        self.assertEqual(self.check("docs/bp/stock.json", ref), [])
        self.assertEqual(self.check("docs/bp/orphans-stock.md", ref), [])
        self.assertEqual(len(self.check("docs/bp/backlog-sharpened-stock.md", ref)), 1)


if __name__ == "__main__":
    unittest.main()


class ModuleIndependenceTests(unittest.TestCase):
    """T-4794 (D-286): a core file naming a module in a permission, route or menu list fails the map check."""

    def fake(self, files: dict[str, str], allow: dict | None = None) -> list[str]:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            base = {"priv/modules/demo/access.json": '{"permissions": [{"name": "DemoRead", "kind": "restricted"}]}',
                    "lib/letflow/modules/demo/demo.ex": "defmodule X do\nend\n"}
            for rel, text in {**base, **files}.items():
                f = root / rel
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_text(text, encoding="utf-8")
            return CAT.module_independence_errors(root, allow or {})

    def test_core_permission_route_and_menu_hits_fail(self):
        errs = self.fake({
            "lib/letflow/api/authorization.ex": "x = [:DemoRead]\n",
            "lib/letflow/api/route_scope.ex": 'def r, do: "/modules/demo/items"\n',
            "web/src/components/layout/navX.ts": "const m = { '/demo/list': 1 }\n",
        })
        self.assertEqual(len(errs), 3, errs)
        for e in errs:
            self.assertIn("a module is declared in its own folder", e)
        self.assertIn("authorization.ex:1:", errs[0])

    def test_same_line_in_the_module_folder_comments_and_allow_list_pass(self):
        files = {
            "lib/letflow/modules/demo/router.ex": "x = [:DemoRead]\ny = \"/modules/demo/items\"\n",
            "lib/letflow/api/authorization.ex": "# [:DemoRead] in a comment\n",
            "web/src/modules/demo/nav.ts": "const m = { '/demo/list': 1 }\n",
        }
        self.assertEqual(self.fake(files), [])

    def test_string_form_any_core_lib_file_and_doc_body(self):
        errs = self.fake({
            "lib/letflow/other/gate.ex": 'def g, do: ["DemoRead"]\n',
            "lib/letflow/other/doc.ex": '@moduledoc """\nsee :DemoRead here\n"""\nx = 1\n',
        })
        self.assertEqual(len(errs), 1, errs)
        self.assertIn("gate.ex:1:", errs[0])

    def test_allow_list_is_exact_lines_a_second_hit_in_the_same_file_fails(self):
        f = "lib/letflow/api/authorization.ex"
        ok = "x = [:DemoRead]"
        allow = {f: {ok}}
        self.assertEqual(self.fake({f: ok + "\n"}, allow), [])
        errs = self.fake({f: ok + "\ny = [:DemoRead, 1]\n"}, allow)
        self.assertEqual(len(errs), 1, errs)
        self.assertIn(f + ":2:", errs[0])
        # a different module id in the allow-listed file is not silenced either
        two = {"priv/modules/other/access.json": '{"permissions": [{"name": "OtherRead"}]}'}
        errs = self.fake({f: ok + "\nz = [:OtherRead]\n", **two}, allow)
        self.assertEqual(len(errs), 1, errs)
        self.assertIn("module other", errs[0])

    def test_the_trunk_passes(self):
        self.assertEqual(CAT.module_independence_errors(SCRIPTS.parent), [])
