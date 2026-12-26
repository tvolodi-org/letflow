# Generates priv/modules/hr/pack.json from the two entity-definition documents under
# priv/modules/hr/entity_definitions/ (T-4404 (HR slice H1)). Same provenance choice as the exam
# pack (priv/modules/exam/generate_pack.exs): pack.json is committed and this script is the only
# thing that may write it. A drift-guard test that re-reads the sources and compares is planned at
# test/letflow/modules/hr/pack_drift_test.exs (added by TEST-DESIGNER).
#
# Run with:  MIX_ENV=test mix run --no-start priv/modules/hr/generate_pack.exs
#
# Pure content assembly. Reads no database and writes nothing but pack.json.

pack_dir = Path.join([File.cwd!(), "priv", "modules", "hr"])
definitions_dir = Path.join(pack_dir, "entity_definitions")

# Emitted order; install is order-insensitive, activation order is on_install/3's list.
entity_types = ~w(
  hr_employee_card
  hr_company_signer
  hr_order
  hr_order_reg_ls
  hr_order_reg_k
  hr_order_reg_p
  hr_time_record
  hr_timesheet_month
  hr_hiring_application
  hr_contract
  hr_contract_register
  hr_assignment
  hr_dismissal_document
  hr_notice_register
  hr_leave_application
  hr_leave_movement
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
      :crypto.hash(:sha256, "letflow-hr:" <> entity_type)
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

# T-4436 (H3 B3): the hiring process, five user tasks in order. The role is the officer's name only:
# the officers are a per-user list, not a role. `module_task`: only the HR routes move the tasks.
hiring_steps = Letflow.Modules.Hr.HiringProcess.steps()
hiring_nodes = ["start"] ++ hiring_steps ++ ["end"]

hiring_definition = %{
  "definition_id" => "00501000-0000-0040-0090-000000004436",
  "process_key" => "hr_hiring",
  "version" => "1.0.0",
  "graph" => %{
    "nodes" =>
      [%{"id" => "start", "node_type" => "START"}] ++
        Enum.map(hiring_steps, fn step ->
          %{
            "id" => step,
            "node_type" => "HUMAN_TASK",
            "attributes" => %{"role" => "HR_CHIEF_OFFICER", "module_task" => true}
          }
        end) ++ [%{"id" => "end", "node_type" => "END"}],
    "edges" =>
      hiring_nodes
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.with_index(1)
      |> Enum.map(fn {[source, target], n} ->
        %{"id" => "e#{n}", "source" => source, "target" => target}
      end)
  }
}

# T-4431 (H2 B7): the approval process of the mode `by process roles`: one stage task, addressed by the
# stored route of the module (`approval_route`); only the HR order routes move it (`module_task`).
order_approval_definition = %{
  "definition_id" => "00501000-0000-0040-0090-000000004431",
  "process_key" => "hr_order_approval",
  "version" => "1.0.0",
  "graph" => %{
    "nodes" => [
      %{"id" => "start", "node_type" => "START"},
      %{
        "id" => "approve",
        "node_type" => "HUMAN_TASK",
        "attributes" => %{
          "role" => "HR_CHIEF_OFFICER",
          "module_task" => true,
          "approval_route" => true
        }
      },
      %{"id" => "end", "node_type" => "END"}
    ],
    "edges" => [
      %{"id" => "e1", "source" => "start", "target" => "approve"},
      %{"id" => "e2", "source" => "approve", "target" => "end"}
    ]
  }
}

document = %{
  "pack_id" => "letflow-hr",
  "version" => "0.14.0",
  "bpm_export_schema_version" => Letflow.Definitions.ExportImport.export_schema_version(),
  # Carried for symmetry with export/3's output, which emits it.
  # parse_document/1 never reads this key -- a document omitting it still
  # parses. Fixed, not DateTime.utc_now/0, so regeneration from unchanged
  # sources is byte-identical and a spurious diff never appears.
  "exported_at" => "2026-10-19T00:00:00Z",
  "definitions" => [hiring_definition, order_approval_definition],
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
