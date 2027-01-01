# REQ-967: the record of criterion 8 (matrix refusal) and of the criterion 6 table

Written 1 Jan 2027 (T-5625), from the merged code and the goldens. It changes no grant and no code.
No slice summary or pull request carried the criterion 8 record; this page is that record.
Requirement: `docs/requirements.yaml`, entry REQ-967.

## Criterion 8: without the signed entries the matrix check refuses all 32 pairs

Method, run on 1 Jan 2027 in a throwaway clone, once for each of the two grant slices as merged:

1. Check out the merged commit of the slice; the baseline is its first parent (the trunk the
   squash commit landed on).
2. Run `MIX_ENV=dev mix letflow.permission_matrix --check --baseline-ref HEAD^`.
3. Delete only the `grants_widening` entries of the four plant roles that cite D-290 (the
   `role_grants` stay) and run the same command again.

| Slice | Commit | Baseline | With the entries | Without the entries |
|---|---|---|---|---|
| REQ-936 part 4 (`stock` 0.32.0, `catalog_items` 0.9.0) | `b8a0f2803` | `697eef6cb` | exit 0, `result=pass`, 5 signed widenings | exit 1, 5 pairs refused |
| REQ-936 part 5 (`mes_core` 0.18.0) | `141aa70ac` | `5953d359c` | exit 0, `result=pass`, 27 signed widenings | exit 1, 27 pairs refused |

The two passing runs end with:

```
PERMISSION-MATRIX-REPORT v1 baseline=697eef6cb1bc04f941413fe6e28ac3f7fb722004 head=b8a0f28030bc3ba02b8058bbaf7859110e346dad labels=core_change result=pass
PERMISSION-MATRIX-REPORT v1 baseline=5953d359cc7c49cb72d420d1e67d326c2c3fe114 head=141aa70ac70cd9ca1336e32691e87122b1ca0b38 labels=core_change result=pass
```

The 32 refusals (reason `module_grant`, from `Letflow.Api.PermissionMatrix`), as printed:

```
  widening refused (module_grant): MES_OPERATOR gains StockPost; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QA_RELEASER gains CatalogLotQuality; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QA_RELEASER gains StockRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QC_ANALYST gains StockRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains StockRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_OPERATOR gains MesBatchPost; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_OPERATOR gains MesDeviationManage; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_OPERATOR gains MesDeviationRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_OPERATOR gains MesRecipeRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_OPERATOR gains MesWorkOrderManage; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_OPERATOR gains MesWorkOrderRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QA_RELEASER gains MesBatchReportRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QA_RELEASER gains MesDeviationManage; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QA_RELEASER gains MesDeviationRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QA_RELEASER gains MesQcManage; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QA_RELEASER gains MesQcRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QA_RELEASER gains MesTraceRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QA_RELEASER gains MesWorkOrderRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QC_ANALYST gains MesBatchReportRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QC_ANALYST gains MesDeviationRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QC_ANALYST gains MesQcManage; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QC_ANALYST gains MesQcRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_QC_ANALYST gains MesTraceRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains MesBatchReportRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains MesDeviationManage; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains MesDeviationRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains MesQcRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains MesRecipeManage; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains MesRecipeRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains MesTraceRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains MesWorkOrderManage; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
  widening refused (module_grant): MES_SHIFT_LEAD gains MesWorkOrderRead; no override until per-tenant grant snapshots exist, except a signed grants_widening entry (0055 D7, D-161)
```

The refused set equals the table of criterion 6 below (32 pairs, compared as sets), and each of
the 32 is an allowed row in the goldens of `priv/permission_matrix/modules/` at the revision
this page was written on.

## Criterion 6: the role x permission table

| Role | Permissions | Pairs |
|---|---|---|
| `MES_OPERATOR` | MesRecipeRead, MesWorkOrderRead, MesWorkOrderManage, MesBatchPost, MesDeviationRead, MesDeviationManage, StockPost | 7 |
| `MES_SHIFT_LEAD` | MesRecipeRead, MesRecipeManage, MesWorkOrderRead, MesWorkOrderManage, MesQcRead, MesTraceRead, MesBatchReportRead, MesDeviationRead, MesDeviationManage, StockRead | 10 |
| `MES_QC_ANALYST` | MesQcRead, MesQcManage, MesBatchReportRead, MesDeviationRead, MesTraceRead, StockRead | 6 |
| `MES_QA_RELEASER` | MesQcRead, MesQcManage, MesWorkOrderRead, MesTraceRead, MesBatchReportRead, MesDeviationRead, MesDeviationManage, StockRead, CatalogLotQuality | 9 |

The `mes_core` golden also allows `MesCertificateRead` to the shift lead and the QA releaser.
Those two pairs came later (REQ-937, `mes_core` 0.19.0) and are not part of this table.

## Who approved the table, and when

What the records show:

- 23 Dec 2026: portfolio DECISIONS D-290 opens the four role names, "with grants as the plan row
  says", and says the owner can object at any time. It does not contain the table.
- 27 Dec 2026, 02:51 UTC: this note was appended to the task texts of the two grant slices
  (T-5136 and T-5141), before the implement step of either started:
  "PM decision 27 Dec (D-290, permission model D-279): the role x permission table of REQ-936
  criterion 2 (repeated in REQ-967 criterion 6) is APPROVED as written."

What they do not show:

- The approval is recorded as the PM's decision. No record found says that the table was sent to
  the owner in person, or that the owner confirmed it. This page does not claim either.
- Criterion 6 says the table goes to the owner of the permission model before a build task of the
  grant slices exists. The two build tasks were created on 23 Dec 2026, four days before the
  note. The approval came before they were built, not before they existed.
