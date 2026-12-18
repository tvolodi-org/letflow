"""Tests of scripts/bp/refs_to_names.py: the `path:LINE` code references of a map become `path::NAME`.

The tool runs on a small fake checkout (no network, no database, no model): a rule file of the
hr area (the inventory item a line reference names) and the map of the area. The last test
covers a SPLIT area: its map is generated from the row files, so the tool writes the row files
and leaves the generated map alone.

Run: python3 -B -m unittest -v scripts/bp/tests/test_refs_to_names.py   (from the repository root)
"""

import contextlib
import io
import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import refs_to_names  # noqa: E402

RULE_FILE = "lib/letflow/modules/hr/demo_rules.ex"
RULE_SOURCE = """defmodule Letflow.Modules.Hr.DemoRules do
  @moduledoc false

  def demo_rule(value) do
    value
  end
end
"""


class ToolCase(unittest.TestCase):
    """A copy of the fake checkout the tool runs on."""

    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix="refs-to-names-test-"))
        self.addCleanup(shutil.rmtree, self.dir, True)
        self.root = self.dir / "proj"
        rule = self.root / RULE_FILE
        rule.parent.mkdir(parents=True, exist_ok=True)
        rule.write_text(RULE_SOURCE, encoding="utf-8")

    def run_tool(self, *args):
        """Run the tool on the fake checkout; returns (exit code, stdout and stderr)."""
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = refs_to_names.main(["--root", str(self.root)] + list(args))
        return code, out.getvalue()

    def write_map(self, entries, area="hr"):
        path = self.root / "docs/bp" / f"{area}.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(entries, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    def write_rows(self, entries, area="hr"):
        """The rows of a split area: one file per row and the index file."""
        directory = self.root / "docs/bp" / area / "rows"
        directory.mkdir(parents=True, exist_ok=True)
        for entry in entries:
            (directory / f"{entry['id']}.json").write_text(
                json.dumps(entry, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
            )
        (directory / "_order.json").write_text(
            json.dumps([e["id"] for e in entries], indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )
        return directory

    def entry(self, ref):
        return {
            "id": "BP-HR-01",
            "area": "hr",
            "title": "A demo process",
            "description": "The demo process of the test.",
            "actors": [{"role": "TENANT_ADMIN", "permission": "HrWrite"}],
            "tasks": [
                {
                    "actor": "TENANT_ADMIN",
                    "forms": [],
                    "functions": [],
                    "route": "POST /api/v1/hr/demo",
                    "code_refs": [ref],
                    "result": "a demo",
                }
            ],
            "status": "planned",
        }


class Convert(ToolCase):
    def test_a_line_reference_becomes_a_name(self):
        self.write_map([self.entry(f"{RULE_FILE}:4")])
        code, out = self.run_tool("hr")
        self.assertEqual(code, 0, out)
        entries = json.loads((self.root / "docs/bp/hr.json").read_text(encoding="utf-8"))
        refs = entries[0]["tasks"][0]["code_refs"]
        self.assertEqual(len(refs), 1)
        self.assertIn("::", refs[0])

    def test_the_check_mode_writes_nothing(self):
        self.write_map([self.entry(f"{RULE_FILE}:4")])
        before = (self.root / "docs/bp/hr.json").read_bytes()
        code, out = self.run_tool("hr", "--check")
        self.assertEqual(code, 1)
        self.assertIn("could be converted", out)
        self.assertEqual((self.root / "docs/bp/hr.json").read_bytes(), before)


class SplitArea(ToolCase):
    """A split area has a GENERATED map: the tool writes the row files, not the map."""

    def test_the_tool_writes_the_row_files_and_leaves_the_generated_map_alone(self):
        self.write_rows([self.entry(f"{RULE_FILE}:4")])
        map_path = self.root / "docs/bp/hr.json"
        map_path.write_text("[]\n", encoding="utf-8")
        code, out = self.run_tool("hr")
        self.assertEqual(code, 0, out)
        self.assertIn("the map of hr is generated", out)
        row = json.loads(
            (self.root / "docs/bp/hr/rows/BP-HR-01.json").read_text(encoding="utf-8")
        )
        self.assertIn("::", row["tasks"][0]["code_refs"][0])
        self.assertEqual(map_path.read_text(encoding="utf-8"), "[]\n")


if __name__ == "__main__":
    unittest.main()
