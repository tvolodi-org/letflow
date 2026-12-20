"""T-4759: the committed baseline of the doc-citations check holds exactly the claims that do not hold.

`scripts/doc_citations.py` reads every doc page of the tree and reports the claims that do not
hold. The known-stale ones live in `scripts/doc_citations_baseline.json`; the CI job "Doc citations
(merged tree)" refuses a claim OUTSIDE that list, and `--strict-baseline` also refuses a list entry
that now holds, so the list may only shrink.

The burn-down of the list (T-4759, batch 1 of 8) rewrote it: it held 976 entries in 151 pages, of
which 908 already held on the tree (the trunk fixed those pages without regenerating the file), so
the list was stale in bulk and did not say what it claimed to say. After the rewrite the list is
the exact set of the claims that do not hold. The batches since (T-4799, batch 2 of 8; T-4813,
batch 6 of 8; T-4848, batch 8 of 8) fix the claims of their batch on their pages and remove them
from the list. Batch 6 and batch 8 pin their own claims below; the batches 3 to 5 and 7 fixed theirs
without adding a constant here, so the constants below are not continuous.

This test reads the REAL tree (the checkout the suite runs in), so the list cannot rot again:

  * a claim that does not hold and is not in the list is a red (the list must name every one),
  * a list entry that now holds is a red (the list may only shrink; the remedy is the tool's own
    `python3 scripts/doc_citations.py --write-baseline`),
  * the claims of a finished batch hold on their pages and are not in the list any more.

The suite runs in CI through the job "Run scripts/uat/tests" and through the backend gate
(`test/scripts/uat_tooling_test.exs` runs this whole directory).
"""
import importlib.util
import json
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "doc_citations.py"
spec = importlib.util.spec_from_file_location("doc_citations", SCRIPT)
dc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dc)

ROOT = Path(__file__).resolve().parents[3]

# T-4759, batch 1 of 8: the claims of the batch, as the baseline wrote them.
BATCH_1 = {
    "docs/assets/government-lists.md": ["value:priv/print_forms/z3.json:0079"],
    "docs/design/on-premise-delivery.md": ["pointer:127.0.0.1:3201"],
    "docs/frontend/iss-0662-entity-crud-page-click-freeze-fix.md": ["pointer:127.0.0.1:4173"],
    "docs/migration/decisions/0013-authorization-role-set.md": ["value:bpm-default.json:175"],
    "docs/migration/decisions/0079-opening-balances-and-ledger-xlsx.md": [
        "value:priv/modules/catalog_items/entity_definitions/catalog_item.json:0073"
    ],
    "docs/migration/stage-11-modular-platform.md": ["value:priv/solutions/bilimbaga.json:0039"],
    "docs/status/bandit-advisories-exposure-2026-11.md": [
        "pointer:127.0.0.1:3201",
        "pointer:127.0.0.1:3113",
    ],
    "docs/status/ci-shard-balance-2026-10-25.md": ["value:test/shard_manifest.txt:40150826845"],
    "docs/uat/ba-decisions/T-1956.md": ["value:web/package.json:107"],
}

# T-4799, batch 2 of 8: the claims of the batch, as the baseline wrote them. Every one of them was
# the checker's line-scoped VALUE rule: the source line named one layout file and a number that
# belongs to something else (the year of a date, an HTTP status), so the line asserted that the
# layout holds that number. The layout files hold no 3+ digit number at all.
BATCH_2 = {
    "docs/status/official-forms-audit.md": [
        "value:priv/print_forms/da1.json:2026",
        "value:priv/print_forms/da2.json:2026",
        "value:priv/print_forms/da3.json:2026",
        "value:priv/print_forms/da4.json:2026",
        "value:priv/print_forms/inv8.json:2026",
        "value:priv/print_forms/z1.json:2026",
        "value:priv/print_forms/z6.json:2026",
        "value:priv/print_forms/z7.json:2026",
    ],
    "docs/assets/kz-forms-mapping.md": [
        "value:priv/print_forms/da2.json:422",
        "value:priv/print_forms/inv8.json:422",
    ],
}

# T-4813, batch 6 of 8: the claims of the batch, as the baseline wrote them. Every one of them was
# the checker's line-scoped VALUE rule again: the line named ONE artifact file in a code span and
# quoted numbers of three digits or more that belong to something else (the seconds of a shard
# partition, a count of lines, the year of a date), so the line asserted that the artifact holds
# that number. The pages were fixed in prose: the artifact is named in words instead of in a code
# span, so the line is no longer read as a value claim, and no artifact was changed to fit a page.
BATCH_6 = {
    "docs/bp/test-audit-mix.md": [
        "value:shard_manifest.txt:1337",
        "value:shard_manifest.txt:1399",
        "value:shard_manifest.txt:1671",
        "value:shard_manifest.txt:764",
    ],
    "docs/bp/hr/h1-module-shell.md": ["value:web/.eslintrc.json:0039"],
    "docs/bp/backlog-sharpened-procurement.md": ["value:rc-sec-procurement.json:120"],
    "docs/bp/hr/h6-timesheet.md": [
        "value:priv/modules/hr/entity_definitions/hr_time_record.json:450",
        "value:priv/print_forms/messages.json:400",
    ],
    "docs/security-probes/G-12.md": ["value:priv/security/advisory-allow.json:2026"],
    "docs/bp/assets.ru-review.m4.md": ["value:priv/print_forms/messages.json:106"],
}

# T-4848, batch 8 of 8: the claims of the batch, as the baseline wrote them. Every one of them was
# the checker's line-scoped VALUE rule again: the line named ONE artifact file in a code span and
# quoted a number of three digits or more that belongs to something else (the year the calendar
# seed stops at, the planned size of a build task, an HTTP status, a decision id, the number of
# places of the Qoimeks rehearsal data, the seconds a chain took), so the line asserted that the
# artifact holds that number. The pages were fixed in prose: the artifact is named in words instead
# of in a code span, so the line is no longer read as a value claim, and no artifact was changed to
# fit a page.
BATCH_8 = {
    "docs/bp/hr/hr-audit-2026-12.md": ["value:working_calendar_2026.json:2027"],
    "docs/bp/hr/codes-table.md": ["value:priv/country_pack/KZ/time_codes.json:400"],
    "docs/frontend/frontend-requirements.md": [
        "value:priv/keycloak/realms/bpm-default.json:0035"
    ],
    "docs/bp/backlog-sharpened-master.review.md": ["value:master07_code_tags.csv:134"],
    "docs/bp/backlog-sharpened-mes.md": [
        "value:priv/modules/catalog_items/entity_definitions/catalog_lot.json:403",
        "value:priv/modules/mes_core/pack.json:0087",
        "value:priv/modules/mes_core/pack.json:403",
    ],
    "docs/bp/test-audit-uat.md": ["value:BP-01-receive-goods.json:130"],
}


class DocCitationsBaselineTest(unittest.TestCase):
    """The baseline of the checked-out tree, read the way the script reads it."""

    @classmethod
    def setUpClass(cls):
        # {page: [(key, text)]} of the claims that do not hold on this tree
        cls.found = dc.run(ROOT)
        # {page: [key, ...]} of the committed baseline
        cls.committed = json.loads((ROOT / dc.BASELINE).read_text(encoding="utf-8"))

    def test_the_baseline_holds_exactly_the_claims_that_do_not_hold(self):
        failing = {page: {key for key, _ in bad} for page, bad in self.found.items()}
        committed = {page: set(keys) for page, keys in self.committed.items()}

        new = {
            page: sorted(keys - committed.get(page, set()))
            for page, keys in failing.items()
            if keys - committed.get(page, set())
        }
        stale = {
            page: sorted(keys - failing.get(page, set()))
            for page, keys in committed.items()
            if keys - failing.get(page, set())
        }

        self.assertEqual(
            new,
            {},
            "claims that do not hold and are not in the baseline: "
            f"{new} (fix the page or add the claim to {dc.BASELINE})",
        )
        self.assertEqual(
            stale,
            {},
            "baseline entries that now hold (the list may only shrink; run "
            f"'python3 scripts/doc_citations.py --write-baseline'): {stale}",
        )

    def assert_batch_holds_on_its_pages(self, batch):
        for page, keys in batch.items():
            bad = {key for key, _ in self.found.get(page, [])}
            for key in keys:
                self.assertNotIn(key, bad, f"{page}: {key} does not hold on the tree")

    def assert_batch_is_not_in_the_baseline(self, batch):
        for page, keys in batch.items():
            for key in keys:
                self.assertNotIn(
                    key, self.committed.get(page, []), f"{page}: {key} is still in the baseline"
                )

    def test_the_claims_of_batch_1_hold_on_their_pages(self):
        self.assert_batch_holds_on_its_pages(BATCH_1)

    def test_the_claims_of_batch_1_are_not_in_the_baseline(self):
        self.assert_batch_is_not_in_the_baseline(BATCH_1)

    def test_the_claims_of_batch_2_hold_on_their_pages(self):
        self.assert_batch_holds_on_its_pages(BATCH_2)

    def test_the_claims_of_batch_2_are_not_in_the_baseline(self):
        self.assert_batch_is_not_in_the_baseline(BATCH_2)

    def test_the_claims_of_batch_6_hold_on_their_pages(self):
        self.assert_batch_holds_on_its_pages(BATCH_6)

    def test_the_claims_of_batch_6_are_not_in_the_baseline(self):
        self.assert_batch_is_not_in_the_baseline(BATCH_6)

    def test_the_claims_of_batch_8_hold_on_their_pages(self):
        self.assert_batch_holds_on_its_pages(BATCH_8)

    def test_the_claims_of_batch_8_are_not_in_the_baseline(self):
        self.assert_batch_is_not_in_the_baseline(BATCH_8)


if __name__ == "__main__":
    unittest.main()
