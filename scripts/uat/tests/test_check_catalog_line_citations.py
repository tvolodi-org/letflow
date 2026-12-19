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
