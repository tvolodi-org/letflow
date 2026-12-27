# Generates priv/modules/stock/pack.json from the entity-definition documents under
# priv/modules/stock/entity_definitions/ (GH #3749 / REQ-712, GH #3737 / REQ-700). Same provenance choice as the exam
# pack (priv/modules/exam/generate_pack.exs): pack.json is committed and this script is the only
# thing that may write it. A drift-guard test that re-reads the sources and compares is at
# test/letflow/modules/stock/pack_drift_test.exs.
#
# Run with:  MIX_ENV=test mix run --no-start priv/modules/stock/generate_pack.exs
#
# Pure content assembly. Reads no database and writes nothing but pack.json.

pack_dir = Path.join([File.cwd!(), "priv", "modules", "stock"])
definitions_dir = Path.join(pack_dir, "entity_definitions")

# Emitted order; install is order-insensitive, activation order is on_install/3's list.
entity_types = ~w(
  stock_receipt
  stock_receipt_line
  stock_opening
  stock_opening_line
  stock_quick_count
  stock_quick_count_line
  stock_inspection
  stock_inspection_line
  stock_issue
  stock_issue_line
  stock_writeoff
  stock_writeoff_line
  stock_writeoff_commission_member
  stock_transfer
  stock_transfer_line
  stock_handover
  stock_handover_line
  stock_return
  stock_return_line
  count_order
  count_order_scope
  count_commission_member
  count_sheet_line
  count_entry
  count_signature
  count_freeze_location
  stock_posting_mark
  stock_conclusion
  stock_conclusion_item
)

# Mirrors solution_pack.ex's atomize_definition_json/1 whitelists, for the sole
# purpose of computing the real logical-shape digest the way
# Letflow.Entities.Definition.Shape.logical_shape_of/1 would. The install path
# does its own atomisation from the string-keyed definition_json this script
# emits verbatim; this atomisation never reaches pack.json.
top_level_keys = %{
  "name" => :name,
  "display_name" => :display_name,
  "description" => :description,
  "fields" => :fields,
  "indexes" => :indexes,
  "foreign_keys" => :foreign_keys,
  "constraints" => :constraints
}

# Mirrors Letflow.Definitions.SolutionPack's @field_keys, except the GH #2532
# range keys (min/max/non_negative): deliberately not mirrored -- exam types
# declare no bounds (lib/letflow/design/gh2532-field-min-max-non-negative.md §2.2).
field_keys = %{
  "name" => :name,
  "type" => :type,
  "required" => :required,
  "queried" => :queried,
  "enum_values" => :enum_values,
  "decimal_precision" => :decimal_precision,
  "decimal_scale" => :decimal_scale,
  "decimal_strict" => :decimal_strict,
  "default" => :default,
  "locales" => :locales,
  "search_strategy" => :search_strategy
}

field_types = %{
  "string" => :string,
  "integer" => :integer,
  "decimal" => :decimal,
  "boolean" => :boolean,
  "date" => :date,
  "datetime" => :datetime,
  "enum" => :enum,
  "json" => :json,
  "localized_text" => :localized_text
}

search_strategies = %{"plain" => :plain, "fulltext" => :fulltext}
index_keys = %{"name" => :name, "fields" => :fields, "unique" => :unique}

fk_keys = %{
  "name" => :name,
  "field" => :field,
  "references_entity" => :references_entity,
  "references_field" => :references_field
}

constraint_keys = %{"name" => :name, "type" => :type, "fields" => :fields}

translate = fn raw, whitelist ->
  Map.new(raw, fn {k, v} -> {Map.fetch!(whitelist, k), v} end)
end

atomize = fn raw ->
  top = translate.(raw, top_level_keys)

  top =
    case Map.fetch(top, :fields) do
      {:ok, fields} ->
        Map.put(
          top,
          :fields,
          Enum.map(fields, fn f ->
            f = translate.(f, field_keys)
            f = Map.update!(f, :type, &Map.fetch!(field_types, &1))

            case Map.fetch(f, :search_strategy) do
              {:ok, s} -> Map.put(f, :search_strategy, Map.fetch!(search_strategies, s))
              :error -> f
            end
          end)
        )

      :error ->
        top
    end

  top =
    case Map.fetch(top, :indexes) do
      {:ok, ix} -> Map.put(top, :indexes, Enum.map(ix, &translate.(&1, index_keys)))
      :error -> top
    end

  top =
    case Map.fetch(top, :foreign_keys) do
      {:ok, fks} -> Map.put(top, :foreign_keys, Enum.map(fks, &translate.(&1, fk_keys)))
      :error -> top
    end

  case Map.fetch(top, :constraints) do
    {:ok, cs} ->
      Map.put(
        top,
        :constraints,
        Enum.map(cs, fn c ->
          c = translate.(c, constraint_keys)

          case Map.fetch(c, :type) do
            {:ok, "unique"} -> Map.put(c, :type, :unique)
            :error -> c
          end
        end)
      )

    :error ->
      top
  end
end

packed =
  Enum.map(entity_types, fn entity_type ->
    path = Path.join(definitions_dir, "#{entity_type}.json")
    raw = path |> File.read!() |> Jason.decode!()

    atomised = atomize.(raw)
    :ok = Letflow.Entities.Definition.Validator.validate(atomised)

    logical_shape_version =
      atomised
      |> Letflow.Entities.Definition.Shape.logical_shape_of()
      |> Base.encode16(case: :lower)

    # A stable, content-derived id in UUID text shape (a raw SHA-256 prefix, not
    # a real RFC-4122 UUID -- install's fetch_string/2 only requires a
    # non-empty string), so regenerating this file
    # from unchanged sources produces byte-identical output. install/3 treats
    # entity_definition_id as source provenance only -- it never persists it as
    # the new row's id (create_definition/2 generates that) -- so it need only
    # be a stable string. Derived from the pack id plus the entity type name so
    # two packs never collide.
    entity_definition_id =
      :crypto.hash(:sha256, "letflow-stock:" <> entity_type)
      |> binary_part(0, 16)
      |> Base.encode16(case: :lower)
      |> then(fn h ->
        Enum.join(
          [
            binary_part(h, 0, 8),
            binary_part(h, 8, 4),
            binary_part(h, 12, 4),
            binary_part(h, 16, 4),
            binary_part(h, 20, 12)
          ],
          "-"
        )
      end)

    %{
      "entity_definition_id" => entity_definition_id,
      "name" => Map.fetch!(raw, "name"),
      "display_name" => Map.fetch!(raw, "display_name"),
      "logical_shape_version" => logical_shape_version,
      # Verbatim, unmodified bytes-equivalent of the source document. Never
      # hand-copied -- this is the decoded source object re-encoded.
      "definition_json" => raw
    }
  end)

# T-5067 (REQ-918 part 2E, BP-PLATFORM-40): every approval task (post, reverse, approve) carries
# "approval_route" => true: when the tenant saved a route for the module `stock`, the route decides who may
# approve; with no route the task works as drawn. The `submit` and `inspect` tasks (the author's or the
# storekeeper's own step) carry none.
#
# One HUMAN_TASK with one module_writes line. The role label only routes the task (graph check CHK-09
# wants one): the node's required_permission decides who may claim or complete it (decision 0093 F1/F2).
posting_args = fn names ->
  Map.new(names, fn name -> {name, %{"var" => name}} end)
end

process_definition = fn id, key, node, handler, names ->
  %{
    "definition_id" => id,
    "process_key" => key,
    "version" => "1.0.0",
    "graph" => %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => node,
          "node_type" => "HUMAN_TASK",
          "attributes" => %{
            "role" => "TENANT_ADMIN",
            "required_permission" => "StockApprove",
            "approval_route" => true,
            "module_writes" => [
              %{"module" => "stock", "handler" => handler, "args" => posting_args.(names)}
            ]
          }
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => node},
        %{"id" => "e2", "source" => node, "target" => "end"}
      ]
    }
  }
end

# REQ-726: the opening balance process. A `submit` task (no module_writes, completed by the issuing
# user at issue; its role is a label that differs from approve's, so REQ-464 sees no single-member pair) and an
# `approve` task kept apart by distinct_from; completing `approve` posts.
two_step_definition = fn id, key, handler, names, submit_role ->
  %{
    "definition_id" => id,
    "process_key" => key,
    "version" => "1.0.0",
    "graph" => %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "submit",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => submit_role}
        },
        %{
          "id" => "approve",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{
            "role" => "TENANT_ADMIN",
            "required_permission" => "StockApprove",
            "approval_route" => true,
            "distinct_from" => ["submit"],
            "module_writes" => [
              %{"module" => "stock", "handler" => handler, "args" => posting_args.(names)}
            ]
          }
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "submit"},
        %{"id" => "e2", "source" => "submit", "target" => "approve"},
        %{"id" => "e3", "source" => "approve", "target" => "end"}
      ]
    }
  }
end

base_args = ~w(document_id document_type version_no org_unit_id mark posting)

# T-3096 (owner D-205 / D-222 / D-228): the composite "receive with inspection", the parent of the
# receipt and of the write-off of the damaged goods.
#
# The graph is the one of the re-plan (team repo `docs/pilot-sub-replan-option-b.md` section 1) with
# ONE change of order: the `receipt` child comes FIRST, the `inspect` task before the damage branch.
# The engine refuses a `module_call` step whose path from the START passes a SUB_PROCESS
# (`:module_call_entry_not_supported`, `lib/letflow/definitions/module_calls.ex:210-244`; the
# G2-A amendment allows such a call BESIDE a child, not behind it), and the write-off's six names
# must overwrite the parent's only AFTER the receipt child has read the receipt's own six.
#
# The start variables are built by module code from TWO issued documents (the inspection and the
# receipt it names): the receipt's six names (so the `receipt` child finds them), the inspection's
# two, and the damage read from the SAVED inspection (`damaged_total`, `damaged_lines`). The
# `inspect` task carries no form and no completer_inputs: the damage is content of a saved
# document, never a person's value (decision D-222).
#
# The threshold is ONE literal per pack version (owner question Q3): a damaged quantity above it
# needs the approval of a second person (Q2: the threshold applies to the DAMAGED quantity).
composite_definition = fn id, key, threshold ->
  child_interface = %{
    "inputs" => [
      %{"name" => "document_id", "required" => true, "json_schema" => %{"type" => "string"}},
      %{"name" => "document_type", "required" => true, "json_schema" => %{"type" => "string"}},
      %{"name" => "version_no", "required" => true, "json_schema" => %{"type" => "integer"}},
      %{"name" => "org_unit_id", "required" => true, "json_schema" => %{"type" => "string"}},
      %{"name" => "mark", "required" => true, "json_schema" => %{"type" => "string"}},
      %{"name" => "posting", "required" => true, "json_schema" => %{"type" => "object"}}
    ],
    # A child that merges nothing back: the module fence of a write-like call needs it
    # (`:module_call_foreign_source_refused`, T-3449).
    "outputs" => []
  }

  %{
    "definition_id" => id,
    "process_key" => key,
    "version" => "1.0.0",
    "graph" => %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "receipt",
          "node_type" => "SUB_PROCESS",
          "attributes" => %{
            "definition_name" => "stock_receipt",
            "interface" => child_interface
          }
        },
        %{
          "id" => "inspect",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "STOREKEEPER"}
        },
        %{"id" => "gw_damage", "node_type" => "EXCLUSIVE_GATEWAY"},
        %{
          "id" => "prepare_writeoff",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{
            "module_call" => %{
              "function" => "stock.prepare_writeoff",
              "args" => %{
                "document_id" => %{"var" => "document_id"},
                "version_no" => %{"var" => "version_no"},
                "inspection_document_id" => %{"var" => "inspection_document_id"},
                "inspection_version_no" => %{"var" => "inspection_version_no"},
                # Read by the gateways: a trusted arg, so a task completion cannot overwrite it.
                "damaged_total" => %{"var" => "damaged_total"}
              },
              # The six names the handler returns: the write-off the composite's own child posts.
              "writes" => %{
                "document_id" => "string",
                "document_type" => "string",
                "version_no" => "integer",
                "org_unit_id" => "string",
                "mark" => "string",
                "posting" => "object"
              }
            }
          }
        },
        %{"id" => "gw_size", "node_type" => "EXCLUSIVE_GATEWAY"},
        %{
          "id" => "approve",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{
            "role" => "TENANT_ADMIN",
            "required_permission" => "StockApprove",
            "approval_route" => true,
            # The four eyes of the write-off: not the person who confirmed the inspection.
            "distinct_from" => ["inspect"]
          }
        },
        %{
          "id" => "writeoff",
          "node_type" => "SUB_PROCESS",
          "attributes" => %{
            "definition_name" => "stock_writeoff",
            "interface" => child_interface
          }
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "receipt"},
        %{"id" => "e2", "source" => "receipt", "target" => "inspect"},
        %{"id" => "e3", "source" => "inspect", "target" => "gw_damage"},
        %{
          "id" => "e4",
          "source" => "gw_damage",
          "target" => "prepare_writeoff",
          "condition" => "damaged_total > 0"
        },
        %{"id" => "e5", "source" => "gw_damage", "target" => "end", "is_default" => true},
        %{"id" => "e6", "source" => "prepare_writeoff", "target" => "gw_size"},
        %{
          "id" => "e7",
          "source" => "gw_size",
          "target" => "approve",
          "condition" => "damaged_total > #{threshold}"
        },
        %{"id" => "e8", "source" => "gw_size", "target" => "writeoff", "is_default" => true},
        %{"id" => "e9", "source" => "approve", "target" => "writeoff"},
        %{"id" => "e10", "source" => "writeoff", "target" => "end"}
      ]
    }
  }
end

process_definitions = [
  process_definition.(
    "00501000-0000-0040-0080-000000003748",
    "stock_receipt",
    "post",
    "post_document",
    base_args
  ),
  process_definition.(
    "00501000-0000-0040-0080-000000003746",
    "stock_issue",
    "post",
    "post_document",
    base_args
  ),
  process_definition.(
    "00501000-0000-0040-0080-000000071501",
    "stock_writeoff",
    "post",
    "post_document",
    base_args
  ),
  process_definition.(
    "00501000-0000-0040-0080-000000003749",
    "stock_reversal",
    "reverse",
    "reverse_document",
    base_args ++ ["reason_code"]
  ),
  # REQ-721: one posting definition per two-sided kind, same shape as stock_receipt.
  process_definition.(
    "00501000-0000-0040-0080-000000003770",
    "stock_transfer",
    "post",
    "post_document",
    base_args
  ),
  process_definition.(
    "00501000-0000-0040-0080-000000003771",
    "stock_handover",
    "post",
    "post_document",
    base_args
  ),
  process_definition.(
    "00501000-0000-0040-0080-000000003772",
    "stock_return",
    "post",
    "post_document",
    base_args
  ),
  two_step_definition.(
    "00501000-0000-0040-0080-000000003774",
    "stock_opening",
    "post_document",
    base_args,
    "STOCK_OPENING_SUBMIT"
  ),
  # REQ-854: the quick count, the shape of the opening (`submit` completed by the counter at issue,
  # `approve` kept apart by distinct_from; completing it posts the cause count_set).
  two_step_definition.(
    "00501000-0000-0040-0080-000000004564",
    "stock_quick_count",
    "post_document",
    base_args,
    "STOCK_QUICK_COUNT_SUBMIT"
  ),
  # REQ-718: the posting of a signed count (cause count_difference), one HUMAN_TASK `post`.
  process_definition.(
    "00501000-0000-0040-0080-000000003763",
    "stock_count_posting",
    "post",
    "post_count",
    base_args
  ),
  # T-3096: the composite "receive with inspection" (owner D-205 / D-222 / D-228).
  composite_definition.(
    "00501000-0000-0040-0080-000000003775",
    "stock_receive_inspect",
    1
  )
]

document = %{
  "pack_id" => "letflow-stock",
  "version" => "0.2.0",
  "bpm_export_schema_version" => Letflow.Definitions.ExportImport.export_schema_version(),
  # Carried for symmetry with export/3's output, which emits it.
  # parse_document/1 never reads this key -- a document omitting it still
  # parses. Fixed, not DateTime.utc_now/0, so regeneration from unchanged
  # sources is byte-identical and a spurious diff never appears.
  "exported_at" => "2026-10-19T00:00:00Z",
  # REQ-713: the two posting process definitions (start -> one HUMAN_TASK -> end). Install leaves
  # them as module-stamped drafts; the issue and reverse routes activate them lazily.
  "definitions" => process_definitions,
  "variable_schemas" => [],
  # MUST stay []. decision 0027 makes a non-empty array permanently rejected by
  # check_unsupported_sections/1 with {:error, :unsupported_pack_section}.
  "service_catalog_entries" => [],
  "entity_definitions" => packed,
  "manifest" => %{"required_roles" => []}
}

output = Path.join(pack_dir, "pack.json")
File.write!(output, Jason.encode!(document, pretty: true) <> "\n")

IO.puts("wrote #{output} (#{length(packed)} entity definitions)")
