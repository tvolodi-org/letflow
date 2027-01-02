# Generates priv/modules/assets/pack.json from the entity-definition documents under
# priv/modules/assets/entity_definitions/ (GH #3894 / REQ-748). Same provenance choice as the exam
# pack (priv/modules/exam/generate_pack.exs): pack.json is committed and this script is the only
# thing that may write it. A drift-guard test that re-reads the sources and compares is planned at
# test/letflow/modules/assets/pack_drift_test.exs (added by TEST-DESIGNER).
#
# Run with:  MIX_ENV=test mix run --no-start priv/modules/assets/generate_pack.exs
#
# Pure content assembly. Reads no database and writes nothing but pack.json.

pack_dir = Path.join([File.cwd!(), "priv", "modules", "assets"])
definitions_dir = Path.join(pack_dir, "entity_definitions")

# Emitted order; install is order-insensitive, activation order is on_install/3's list.
entity_types = ~w(
  assets_card
  assets_commission
  assets_commission_line
  assets_change
  assets_change_line
  assets_handover
  assets_handover_line
  assets_writeoff
  assets_writeoff_line
  assets_writeoff_commission_member
  assets_posting_mark
  assets_kind_change
  assets_kind_change_line
  assets_opening
  assets_opening_line
  assets_count_order
  assets_count_scope
  assets_count_member
  assets_count_line
  assets_count_entry
  assets_count_signature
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
      :crypto.hash(:sha256, "letflow-assets:" <> entity_type)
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

# T-5065 (REQ-918 part 2C, BP-PLATFORM-40): every approval task carries "approval_route" => true: when
# the tenant saved a route for the module `assets`, the route decides who may approve; with no route
# the task works as drawn. The `submit` and `request` tasks (the author's step) carry none.
#
# GH #3890 / REQ-752: one HUMAN_TASK with one module_writes line. The role label only routes the
# task (graph check CHK-09 wants one): required_permission decides who may claim or complete it,
# following the StockApprove guard of decision 0093 F1/F2.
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
            "required_permission" => "AssetsApprove",
            "approval_route" => true,
            "module_writes" => [
              %{"module" => "assets", "handler" => handler, "args" => posting_args.(names)}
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

base_args = ~w(document_id document_type version_no org_unit_id mark posting)

# GH #3901 / REQ-760: the change of kind posts two entries in ONE task completion: the asset
# side (module assets: mark, cards, entry) and the stock side (module stock: mark, entry). The stock
# line takes the `stock_posting` variable as its `posting`.
kind_change_definition = fn ->
  stock_args = Map.put(posting_args.(base_args), "posting", %{"var" => "stock_posting"})

  %{
    "definition_id" => "00501000-0000-0040-0084-000000003901",
    "process_key" => "assets_kind_change",
    "version" => "1.0.0",
    "graph" => %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "post",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{
            "role" => "TENANT_ADMIN",
            "required_permission" => "AssetsApprove",
            "approval_route" => true,
            "module_writes" => [
              %{
                "module" => "assets",
                "handler" => "post_kind_change",
                "args" => posting_args.(base_args)
              },
              %{"module" => "stock", "handler" => "post_kind_change_out", "args" => stock_args}
            ]
          }
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "post"},
        %{"id" => "e2", "source" => "post", "target" => "end"}
      ]
    }
  }
end

# GH #3901 / REQ-760 part B: the pair reversal. ONE task completion reverses the asset entry (mark,
# the created cards retired) and the stock entry (mark); the stock line takes `stock_posting`.
kind_change_reversal_definition = fn ->
  args = base_args ++ ["reason_code"]
  stock_args = Map.put(posting_args.(args), "posting", %{"var" => "stock_posting"})

  definition =
    process_definition.(
      "00501000-0000-0040-0087-000000003901",
      "assets_kind_change_reversal",
      "reverse",
      "reverse_document",
      args
    )

  update_in(definition, ["graph", "nodes"], fn nodes ->
    Enum.map(nodes, fn
      %{"id" => "reverse"} = node ->
        update_in(node, ["attributes", "module_writes"], fn lines ->
          lines ++
            [%{"module" => "stock", "handler" => "reverse_document", "args" => stock_args}]
        end)

      node ->
        node
    end)
  end)
end

# G5 part 2 (GH #4037, decision 0083): the opening posts in two steps, as the stock opening does: a
# `submit` task (completed by the issuing user at issue; its role is a label that differs from
# approve's) and an `approve` task kept apart from it by distinct_from; completing `approve` posts.
opening_definition = fn ->
  %{
    "definition_id" => "00501000-0000-0040-0085-000000004037",
    "process_key" => "assets_opening",
    "version" => "1.0.0",
    "graph" => %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "submit",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "ASSETS_OPENING_SUBMIT"}
        },
        %{
          "id" => "approve",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{
            "role" => "TENANT_ADMIN",
            "required_permission" => "AssetsApprove",
            "approval_route" => true,
            "distinct_from" => ["submit"],
            "module_writes" => [
              %{
                "module" => "assets",
                "handler" => "post_document",
                "args" => posting_args.(base_args)
              }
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

# T-2849 (owner D-205 / D-222 / D-228, PILOT-SUB lane): the composite "fixed asset acquisition".
# The parent ships IN the module pack (owner_module = assets) so it may call the module-only child
# `assets_commission` (T-2444, PM decision of 26 Nov 13:55). A commission issued with the flag
# `acquisition` starts it. `request` is completed by the issuing user; `decide` is the approval of a
# second person; `commission` is the shipped posting definition as a SUB_PROCESS child with the
# commission's six names (copied by name, NO outputs: the module fence of T-3449); `receive` is the
# reception of the asset by the responsible person. No node declares a form or a completer input:
# every typed value (supplier, invoice, acceptance) belongs to a document form (D-222).
acquire_definition = fn id, key ->
  %{
    "definition_id" => id,
    "process_key" => key,
    "version" => "1.0.0",
    "graph" => %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "request",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "ASSETS_ACQUIRE_REQUEST"}
        },
        %{
          "id" => "decide",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{
            "role" => "TENANT_ADMIN",
            "required_permission" => "AssetsApprove",
            "approval_route" => true,
            "distinct_from" => ["request"]
          }
        },
        %{
          "id" => "commission",
          "node_type" => "SUB_PROCESS",
          "attributes" => %{
            "definition_name" => "assets_commission",
            "interface" => %{
              "inputs" =>
                Enum.map(
                  [
                    {"document_id", "string"},
                    {"document_type", "string"},
                    {"version_no", "integer"},
                    {"org_unit_id", "string"},
                    {"mark", "string"},
                    {"posting", "object"}
                  ],
                  fn {name, type} ->
                    %{"name" => name, "required" => true, "json_schema" => %{"type" => type}}
                  end
                ),
              "outputs" => []
            }
          }
        },
        %{
          "id" => "receive",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "TENANT_ADMIN", "required_permission" => "AssetsRead"}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "request"},
        %{"id" => "e2", "source" => "request", "target" => "decide"},
        %{"id" => "e3", "source" => "decide", "target" => "commission"},
        %{"id" => "e4", "source" => "commission", "target" => "receive"},
        %{"id" => "e5", "source" => "receive", "target" => "end"}
      ]
    }
  }
end

process_definitions = [
  process_definition.(
    "00501000-0000-0040-0080-000000003891",
    "assets_commission",
    "post",
    "post_document",
    base_args
  ),
  process_definition.(
    "00501000-0000-0040-0080-000000003890",
    "assets_reversal",
    "reverse",
    "reverse_document",
    base_args ++ ["reason_code"]
  ),
  process_definition.(
    "00501000-0000-0040-0081-000000003889",
    "assets_change",
    "post",
    "post_document",
    base_args
  ),
  process_definition.(
    "00501000-0000-0040-0082-000000003889",
    "assets_handover",
    "post",
    "post_document",
    base_args
  ),
  process_definition.(
    "00501000-0000-0040-0083-000000003889",
    "assets_writeoff",
    "post",
    "post_document",
    base_args
  ),
  kind_change_definition.(),
  kind_change_reversal_definition.(),
  opening_definition.(),
  acquire_definition.("00501000-0000-0040-0086-000000002849", "assets_acquire")
]

document = %{
  "pack_id" => "letflow-assets",
  "version" => "0.7.0",
  "bpm_export_schema_version" => Letflow.Definitions.ExportImport.export_schema_version(),
  # Carried for symmetry with export/3's output, which emits it.
  # parse_document/1 never reads this key -- a document omitting it still
  # parses. Fixed, not DateTime.utc_now/0, so regeneration from unchanged
  # sources is byte-identical and a spurious diff never appears.
  "exported_at" => "2026-10-19T00:00:00Z",
  # GH #3890 / REQ-752: the two posting process definitions (start -> one HUMAN_TASK -> end).
  # Install leaves them as module-stamped drafts; the issue and reverse routes activate them lazily.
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
