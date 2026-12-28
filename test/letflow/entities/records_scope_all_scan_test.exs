defmodule Letflow.Entities.RecordsScopeAllScanTest do
  @moduledoc """
  REQ-518 / GH #2535 slice 2c-ii, T-W17 (design `lib/letflow/design/req518-compiler-scope-filter.md`
  3.7 last paragraph and 5.7; spec `test/specs/REQ-518-2c-ii.md`; SEC code-gate step-17): the
  `scope-all:` scan extended to the `Letflow.Entities.Records` write functions.

  `Records.create_record/2`, `update_record/2`, `delete_record/2` and
  `upsert_record_by_external_ref/2` default to `scope: :all` (no check at all). The default
  exists only for system callers, so every call site in `lib/` OUTSIDE `Letflow.Routers.Entities`
  and `Records` itself must either pass an explicit `scope:` key in its attribute literal or carry
  a `# scope-all: <rule or ruling id>` comment on the call line or the lines just above it.

  The scan PARSES (anti-pattern "a grep-shaped acceptance criterion can be tripped by the
  module's own moduledoc": the words `Records.create_record/2` appear in many moduledocs): it
  finds real CALL nodes in the AST (alias-aware: `alias`, `alias ... as:`, `alias ...{A, B}`, a
  fully qualified name), reads the justification from the comments the tokenizer returns, never
  from strings or docs.

    * the justified non-router sites are PINNED to a ledger (a new unannotated or unlisted site
      fails until it is added here with its rule);
    * the router builds its attribute map in four literals (create, update, delete, import entry)
      and EVERY one of them carries `scope:` (a handler that forgets it would silently take the
      `:all` default for a scoped caller);
    * the scan itself is proven live: a seeded source with a bare call fails, one with a comment
      or a `scope:` key passes.

  No database and no global state, so `async: true`.

  The ledger is written by hand on purpose (T-5244): a new `scope: :all` call site must be SEEN by
  a review. When the pin is red, the failure message names the call sites of every file whose
  count differs, the ledger row to write (in the format the ledger uses) and what a reviewer has to
  check first, so the writer does not have to hunt for the row to add. A call site that carries
  neither a `scope:` key nor a `# scope-all:` comment is named as such: it must be annotated before
  it belongs in the ledger.
  """

  use ExUnit.Case, async: true

  @records_parts [:Letflow, :Entities, :Records]
  @functions [:create_record, :update_record, :delete_record, :upsert_record_by_external_ref]
  # The router and the handler modules it delegates to (GH #2833): the record write, import and
  # attachment handlers hold the Records call sites the router used to hold.
  @router_files [
    "lib/letflow/routers/entities.ex",
    "lib/letflow/routers/entities/record_writes.ex",
    "lib/letflow/routers/entities/record_import.ex",
    "lib/letflow/routers/entities/record_attachments.ex",
    "lib/letflow/routers/entities/support.ex"
  ]
  @records_file "lib/letflow/entities/records.ex"
  @justification ~r/\Ascope-all:\s*\S/
  @lines_above 4

  # file => number of justified call sites, outside the router and Records itself
  @ledger %{
    "lib/letflow/entities/import_upsert.ex" => 1,
    # REQ-651: the catalog masters' import function (managed import path, tenant-wide types)
    "lib/letflow/modules/catalog_items/import.ex" => 1,
    "lib/letflow/modules/exam/anti_cheat.ex" => 1,
    # REQ-582 part B: create_assignment/2 is the exam module's own surface for the seed task
    "lib/letflow/modules/exam/authoring.ex" => 5,
    "lib/letflow/modules/exam/certificate.ex" => 1,
    "lib/letflow/modules/exam/session.ex" => 5,
    "lib/letflow/modules/exam/snapshot.ex" => 1,
    "lib/letflow/modules/catalog_items/lots.ex" => 2,
    # REQ-962: create_item writes the one catalog item under the module Owner
    "lib/letflow/modules/catalog_items/items.ex" => 1,
    # REQ-850: the code_tag import function creates one code per new row
    "lib/letflow/modules/codes/import.ex" => 1,
    "lib/letflow/modules/codes/writes.ex" => 2,
    # REQ-662: the link writers (create, update) of module locations
    "lib/letflow/modules/locations/links.ex" => 2,
    # T-3795 (MES M2): the recipe writers (create, update) of module mes_core
    "lib/letflow/modules/mes_core/recipes.ex" => 2,
    # REQ-750: the asset card writers (create, update) of module assets
    "lib/letflow/modules/assets/cards.ex" => 2,
    # REQ-894: the maintenance work request writers (create, update) of module maintenance
    "lib/letflow/modules/maintenance/requests.ex" => 2,
    # REQ-896: the work order writers (create, update; one helper also changes the ordered request) of module maintenance
    "lib/letflow/modules/maintenance/orders.ex" => 2,
    # M-6: the equipment class writers (create, update) of module maintenance
    "lib/letflow/modules/maintenance/classes.ex" => 2,
    # M-8: the meter writers (create, and the reading entry with its retry replay) of module maintenance
    "lib/letflow/modules/maintenance/meters.ex" => 2,
    # M-7 B, M-9: the plan engine writers (the due rows, the class plan status, the series anchor of a moved date) of module maintenance
    "lib/letflow/modules/maintenance/plans.ex" => 3,
    # REQ-825: the currency migration release task rewrites a card currency (one update)
    "lib/letflow/modules/assets/currency_migration.ex" => 1,
    # REQ-819: the asset count result writer (one update of the order)
    "lib/letflow/modules/assets/count_result.ex" => 1,
    # REQ-817: the asset count sheet writers (create, update)
    "lib/letflow/modules/assets/count_sheet.ex" => 2,
    # REQ-816: the asset count order writers (create, update, delete of the child rows)
    "lib/letflow/modules/assets/counts.ex" => 3,
    # REQ-751: the asset document context (header and line create and update, soft delete)
    # REQ-777: the commission member rows of a write off (create and soft delete)
    "lib/letflow/modules/assets/documents.ex" => 6,
    # T-4406: the HR employee card writer (create); T-4407: the change of a card (update);
    # T-4434: the tax-deduction ticks of the card (update)
    "lib/letflow/modules/hr/cards.ex" => 3,
    # T-4435 (H3 B2): the assignment register writers of hiring (create, delete) and the card status (update);
    # T-4440 (H3 B9): the labour contract writers (create, update);
    # T-4836 (P-12): the approval of a contract (register row create, contract update)
    "lib/letflow/modules/hr/hiring.ex" => 7,
    # T-5146 (REQ-941 part 2): the contract form writes the contract, the register row, the assignment row
    # and the card status in one transaction
    "lib/letflow/modules/hr/contract_form.ex" => 5,
    # T-4587: the cancel of a hiring deletes its draft application, contract and order
    "lib/letflow/modules/hr/hiring_process.ex" => 1,
    # T-4451 (H4-1): the dismissal documents and the notice register row (create, update, delete).
    "lib/letflow/modules/hr/dismissal_documents.ex" => 3,
    # T-4452 (H4-2): the effects of an approved dismissal order (one update: assignment rows and card status)
    "lib/letflow/modules/hr/dismissal_effects.ex" => 1,
    # T-4457 (H5-2): the leave application writers (create, update, delete of a draft)
    "lib/letflow/modules/hr/leave.ex" => 3,
    # T-4458 (H5-3): the leave balance register writer (one movement: taken, returned or a correction)
    "lib/letflow/modules/hr/leave_movements.ex" => 1,
    "lib/letflow/modules/locations/tree.ex" => 2,
    # REQ-660: the legal company and site writers of module org
    "lib/letflow/modules/hr/orders.ex" => 4,
    # T-4408: the Company signer writer (the new period and the close of the open one);
    # T-5311 (REQ-948): the change of a period (its own writer)
    "lib/letflow/modules/hr/signers.ex" => 3,
    # T-4412 (H6-1): the month row of the time sheet, created on first read
    "lib/letflow/modules/hr/timesheets.ex" => 7,
    "lib/letflow/modules/org/masters.ex" => 2,
    # REQ-712: the stock document context (header and line create and update, soft delete)
    # REQ-776: the commission member rows of a write-off (create and soft delete)
    "lib/letflow/modules/stock/documents.ex" => 6,
    # REQ-700: the count order writers (create, update, delete of the child rows) of module stock
    "lib/letflow/modules/stock/counts.ex" => 3,
    # REQ-701: the count sheet writers (create and update of lines, entries and the order header)
    "lib/letflow/modules/stock/count_sheet.ex" => 2,
    # REQ-717: count_signature rows and the order header update (signing, differences)
    # T-4599: the conclusion register writes (create, update, delete; tenant-wide managed types).
    "lib/letflow/modules/stock/conclusions.ex" => 3,
    "lib/letflow/modules/stock/count_differences.ex" => 2,
    "lib/letflow/record_triggers/apply.ex" => 3,
    "lib/letflow/scheduler/record_deadline_sweep.ex" => 1,
    "lib/mix/tasks/letflow.seed.exam_fixtures.ex" => 1
  }

  # ---- the scanner ---------------------------------------------------------------------------

  # [%{file:, function:, line:, has_scope_key?:, justification:}] for every call of a Records
  # write function in `source`
  defp call_sites(source, file) do
    {ast, comments} =
      Code.string_to_quoted_with_comments!(source, columns: false, token_metadata: true)

    comment_by_line =
      Map.new(comments, fn %{line: line, text: text} ->
        {line, text |> String.trim_leading("#") |> String.trim()}
      end)

    aliases = collect_aliases(ast)

    {_, sites} =
      Macro.prewalk(ast, [], fn
        {{:., _meta, [target, fun]}, call_meta, args} = node, acc
        when fun in @functions and is_list(args) ->
          if records?(target, aliases) do
            first = call_meta[:line]
            last = call_meta[:closing][:line] || first

            justification =
              Enum.find_value((first - @lines_above)..last, fn l ->
                text = Map.get(comment_by_line, l)
                if text && Regex.match?(@justification, text), do: text
              end)

            site = %{
              file: file,
              function: fun,
              line: first,
              has_scope_key?: scope_key?(args),
              justification: justification
            }

            {node, [site | acc]}
          else
            {node, acc}
          end

        node, acc ->
          {node, acc}
      end)

    Enum.reverse(sites)
  end

  defp records?({:__aliases__, _, parts}, aliases),
    do: Map.get(aliases, parts, parts) == @records_parts

  defp records?(_other, _aliases), do: false

  # a `scope:` key anywhere inside the literal first argument (map or keyword)
  defp scope_key?([first | _rest]) do
    {_, found?} =
      Macro.prewalk(first, false, fn
        {:scope, _value} = node, _acc -> {node, true}
        {{:__block__, _, [:scope]}, _value} = node, _acc -> {node, true}
        node, acc -> {node, acc}
      end)

    found?
  end

  defp scope_key?([]), do: false

  defp collect_aliases(ast) do
    {_, found} =
      Macro.prewalk(ast, %{}, fn
        {:alias, _, [{:__aliases__, _, parts}]} = node, acc ->
          {node, Map.put(acc, [List.last(parts)], parts)}

        {:alias, _, [{:__aliases__, _, parts}, opts]} = node, acc when is_list(opts) ->
          case Keyword.get(opts, :as) do
            {:__aliases__, _, as_parts} -> {node, Map.put(acc, as_parts, parts)}
            _ -> {node, acc}
          end

        {:alias, _, [{{:., _, [{:__aliases__, _, base}, :{}]}, _, members}]} = node, acc ->
          added =
            for {:__aliases__, _, member} <- members, into: %{} do
              {[List.last(member)], base ++ member}
            end

          {node, Map.merge(acc, added)}

        node, acc ->
          {node, acc}
      end)

    found
  end

  defp lib_files do
    Path.wildcard("lib/**/*.ex")
    |> Enum.reject(&(&1 in [@records_file | @router_files]))
    |> Enum.reject(&String.starts_with?(&1, "lib/letflow/design/"))
  end

  defp router_asts do
    Enum.map(@router_files, fn file ->
      {ast, _} = Code.string_to_quoted_with_comments!(File.read!(file), columns: false)
      ast
    end)
  end

  defp all_sites do
    Enum.flat_map(lib_files(), fn file -> call_sites(File.read!(file), file) end)
  end

  defp unjustified(sites),
    do: Enum.reject(sites, &(&1.has_scope_key? or &1.justification != nil))

  # ===========================================================================================
  describe "the scanner is live (seeded sources)" do
    @bare """
    defmodule Seed do
      alias Letflow.Entities.Records
      def go(attrs, prefix), do: Records.create_record(attrs_literal(), prefix)
      defp attrs_literal, do: %{entity_type: "x"}
    end
    """

    test "a bare call (no scope key, no comment) is reported, in each alias form" do
      forms = [
        @bare,
        String.replace(
          @bare,
          "alias Letflow.Entities.Records",
          "alias Letflow.Entities.Records, as: R"
        )
        |> String.replace("Records.create_record", "R.create_record"),
        String.replace(
          @bare,
          "alias Letflow.Entities.Records",
          "alias Letflow.Entities.{Records, Other}"
        ),
        String.replace(@bare, "alias Letflow.Entities.Records\n", "")
        |> String.replace("Records.create_record", "Letflow.Entities.Records.create_record")
      ]

      for source <- forms do
        assert [site] = call_sites(source, "seed.ex")
        assert [^site] = unjustified([site])
      end
    end

    test "each of the four functions is recognised" do
      for fun <- @functions do
        source = String.replace(@bare, "create_record", Atom.to_string(fun))
        assert [%{function: ^fun}] = call_sites(source, "seed.ex")
      end
    end

    test "a `# scope-all: <rule>` comment on the line above, or inside the call, justifies it; an empty rule or a bare `scope-all` does not" do
      above = String.replace(@bare, "  def go", "  # scope-all: seeded rule\n  def go")
      assert [site] = call_sites(above, "seed.ex")
      assert unjustified([site]) == []

      inside =
        String.replace(
          @bare,
          "Records.create_record(attrs_literal(), prefix)",
          "Records.create_record(\n      # scope-all: seeded rule\n      attrs_literal(),\n      prefix\n    )"
        )

      assert [site] = call_sites(inside, "seed.ex")
      assert unjustified([site]) == []

      for bad <- ["# scope-all:", "# scope-all", "# scope all: x", "# not scope-all: x"] do
        source = String.replace(@bare, "  def go", "  #{bad}\n  def go")
        assert [site] = call_sites(source, "seed.ex")
        assert [^site] = unjustified([site]), bad
      end
    end

    test "a justification far above (outside the window) or only in a string/doc does not count" do
      far =
        String.replace(@bare, "  def go", "  # scope-all: too far\n\n\n\n\n\n  def go")

      assert [site] = call_sites(far, "seed.ex")
      assert [^site] = unjustified([site])

      in_string =
        String.replace(@bare, "  def go", ~s(  @doc "# scope-all: nope"\n  def go))

      assert [site] = call_sites(in_string, "seed.ex")
      assert [^site] = unjustified([site])
    end

    test "an explicit `scope:` key in the attribute literal justifies it (map and keyword forms)" do
      for literal <- ["%{entity_type: \"x\", scope: :all}", "[entity_type: \"x\", scope: scope]"] do
        source = String.replace(@bare, "attrs_literal()", literal)
        assert [site] = call_sites(source, "seed.ex")
        assert site.has_scope_key?
        assert unjustified([site]) == []
      end
    end

    test "a function of another module with the same name is not a Records call" do
      source = """
      defmodule Seed do
        alias Letflow.Other.Records
        def go(a, p), do: Records.create_record(a, p)
      end
      """

      assert call_sites(source, "seed.ex") == []
    end
  end

  # ===========================================================================================
  describe "T-W8 reference-check wiring (BUG-1) and the validator pin" do
    @validator "lib/letflow/entities/record/validator.ex"

    defp identifiers(file) do
      {ast, _} = Code.string_to_quoted_with_comments!(File.read!(file), columns: false)

      {_, found} =
        Macro.prewalk(ast, [], fn
          {name, _, ctx} = node, acc when is_atom(name) and is_atom(ctx) ->
            {node, [Atom.to_string(name) | acc]}

          {{:., _, [_target, fun]}, _, _} = node, acc when is_atom(fun) ->
            {node, [Atom.to_string(fun) | acc]}

          atom, acc when is_atom(atom) ->
            {atom, [Atom.to_string(atom) | acc]}

          bin, acc when is_binary(bin) ->
            {bin, [bin | acc]}

          node, acc ->
            {node, acc}
        end)

      found
    end

    test "the reference check is WIRED: Records calls check_references, the router calls check_references_of_type and check_batch_references (F7 withdrawn; BUG-1)" do
      assert "check_references" in identifiers(@records_file)
      router = Enum.flat_map(@router_files, &identifiers/1)
      assert "check_references_of_type" in router
      assert "check_batch_references" in router
    end

    test "the Validator still reads no reference declaration" do
      hits =
        @validator
        |> identifiers()
        |> Enum.filter(&(&1 =~ ~r/references_entity|foreign_key|reference_check|fk_/))

      assert hits == []
    end

    test "the Validator performs no database read at all (no Repo, Latest, Ecto.Query use)" do
      aliases = identifiers(@validator)
      refute "Repo" in aliases
      refute Enum.any?(aliases, &(&1 in ["get_for_update", "transaction", "query!"]))
    end
  end

  # ===========================================================================================
  describe "T-W17 the real tree" do
    test "every Records write call site outside the router carries a scope key or a `# scope-all:` justification" do
      bare = unjustified(all_sites())

      assert bare == [],
             "unjustified Records calls (pass `scope:` or add `# scope-all: <rule>`):\n" <>
               Enum.map_join(bare, "\n", &"  #{&1.file}:#{&1.line} #{&1.function}")
    end

    test "the justified sites are exactly the pinned ledger (a new caller must be added with its rule)" do
      sites = all_sites()
      counts = Enum.frequencies_by(sites, & &1.file)
      assert counts == @ledger, ledger_message(sites, @ledger)
    end

    test "every ledger site names a rule the SEC rulings know (SEC-518-R1, a tenant-wide-only note, a no-HTTP-user note)" do
      for site <- all_sites() do
        assert site.justification =~ ~r/SEC-518-R1|tenant-wide|no HTTP user|system/, inspect(site)
      end
    end

    test "the router builds EVERY record command attribute literal with `scope:` (four literals: create, update, delete, import entry)" do
      literals =
        Enum.flat_map(router_asts(), fn ast ->
          {_, found} =
            Macro.prewalk(ast, [], fn
              {:%{}, _, pairs} = node, acc when is_list(pairs) ->
                keys = for {k, _v} <- pairs, is_atom(k), do: k

                if :idempotency_key in keys and :entity_type in keys and :actor_id in keys,
                  do: {node, [keys | acc]},
                  else: {node, acc}

              node, acc ->
                {node, acc}
            end)

          found
        end)

      assert length(literals) == 4, inspect(literals)
      assert Enum.all?(literals, &(:scope in &1)), inspect(literals)
    end

    test "the router passes only those literals (or `command_attrs` built from them) to Records" do
      args =
        Enum.flat_map(router_asts(), fn ast ->
          {_, found} =
            Macro.prewalk(ast, [], fn
              {{:., _, [{:__aliases__, _, [:Records]}, fun]}, _, [first | _]} = node, acc
              when fun in [:create_record, :update_record, :delete_record] ->
                {node, [first | acc]}

              node, acc ->
                {node, acc}
            end)

          found
        end)

      assert length(args) == 4
      assert Enum.all?(args, &match?({:command_attrs, _, _}, &1)), inspect(args)
    end
  end

  describe "the failure message of the ledger pin (T-5244)" do
    test "it names the call site to add, the ledger row to write and what to check first" do
      sites = [
        %{
          file: "lib/letflow/modules/seeded/writer.ex",
          function: :create_record,
          line: 42,
          has_scope_key?: false,
          justification: "# scope-all: REQ-999 the seeded writer"
        }
      ]

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert %{} == %{"lib/letflow/modules/seeded/writer.ex" => 1}, ledger_message(sites, %{})
        end

      assert error.message =~ "lib/letflow/modules/seeded/writer.ex:42 create_record"
      assert error.message =~ "REQ-999 the seeded writer"
      assert error.message =~ ~s|    "lib/letflow/modules/seeded/writer.ex" => 1,|
      assert error.message =~ "check before adding it"
    end

    test "it names the ledger row of a file whose count differs" do
      sites = [
        %{
          file: "lib/letflow/modules/seeded/writer.ex",
          function: :create_record,
          line: 42,
          has_scope_key?: false,
          justification: "# scope-all: REQ-999 the seeded writer"
        }
      ]

      pinned = %{"lib/letflow/modules/seeded/writer.ex" => 2}

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert %{"lib/letflow/modules/seeded/writer.ex" => 1} == pinned,
                 ledger_message(sites, pinned)
        end

      assert error.message =~ "the ledger says 2, the tree holds 1"
      assert error.message =~ ~s|    "lib/letflow/modules/seeded/writer.ex" => 1,|
      assert error.message =~ "check before adding it"
    end

    test "it says that a bare call site has NO scope key and NO comment" do
      sites = [
        %{
          file: "lib/letflow/modules/seeded/bare.ex",
          function: :create_record,
          line: 42,
          has_scope_key?: false,
          justification: nil
        }
      ]

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert %{} == %{"lib/letflow/modules/seeded/bare.ex" => 1}, ledger_message(sites, %{})
        end

      refute error.message =~ "an explicit scope: key"
      assert error.message =~ "NO scope: key and NO # scope-all: comment"
      assert error.message =~ "add one before touching the ledger"
    end

    test "it says that a call site with a scope key and no comment still needs the comment" do
      sites = [
        %{
          file: "lib/letflow/modules/seeded/keyed.ex",
          function: :create_record,
          line: 42,
          has_scope_key?: true,
          justification: nil
        }
      ]

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert %{} == %{"lib/letflow/modules/seeded/keyed.ex" => 1}, ledger_message(sites, %{})
        end

      assert error.message =~ "an explicit scope: key, no # scope-all: comment"
      assert error.message =~ "add one before touching the ledger"
    end
  end

  # The failure message of the ledger pin (T-5244). The ledger is a hand-written map on purpose: a
  # new `scope: :all` call site must be SEEN by a review. The message names the call sites of
  # every file whose count differs, the ledger row to write (in the format the ledger uses) and
  # what a reviewer has to check first.
  defp ledger_message(sites, expected) do
    counts = Enum.frequencies_by(sites, & &1.file)
    files = Enum.sort(Enum.uniq(Map.keys(counts) ++ Map.keys(expected)))

    entries =
      for file <- files do
        actual = Map.get(counts, file, 0)
        pinned = Map.get(expected, file)

        # a file that is not in the ledger has no pinned count: `nil` is not a count, so the
        # comparison is written here and not as a filter of the comprehension (a filter would
        # drop the very file the message is about).
        if pinned != actual do
          ledger_entry(file, actual, pinned, Enum.filter(sites, &(&1.file == file)))
        end
      end
      |> Enum.reject(&is_nil/1)

    """
    the `scope: :all` call sites of lib/ are not the pinned ledger:
      the ledger pins #{map_size(expected)} files with #{Enum.sum(Map.values(expected))} call sites, the tree holds #{map_size(counts)} files with #{Enum.sum(Map.values(counts))} call sites
    #{Enum.map_join(entries, "\n", & &1)}
    check before adding it: a call site with no `scope:` key and no `# scope-all:` comment takes the DEFAULT of `Records.create_record/2` and its sisters (no check at all), so the ledger is pinned on purpose: a reviewer must confirm that the new call site has no HTTP user (it is a system or a tenant-wide-only caller) and that its `# scope-all: <rule>` comment names a rule the SEC rulings know (SEC-518-R1, a tenant-wide-only note, a no-HTTP-user note); the other check of the class (every call site outside the router carries a scope key or a justification) must stay green.
    """
  end

  # One file of the ledger: what it says, what the tree holds, the call sites of the file and the
  # row to write.
  defp ledger_entry(file, actual, nil, sites) do
    """
      #{file}: not in the ledger, the tree holds #{actual}
    #{site_lines(sites)}
      the ledger row to add:    "#{file}" => #{actual},
    """
  end

  defp ledger_entry(file, 0, pinned, _sites) do
    """
      #{file}: the ledger says #{pinned}, the tree holds none
      the ledger row to remove:    "#{file}" => #{pinned},
    """
  end

  defp ledger_entry(file, actual, pinned, sites) do
    """
      #{file}: the ledger says #{pinned}, the tree holds #{actual}
    #{site_lines(sites)}
      the ledger row to write:    "#{file}" => #{actual},
    """
  end

  # The call sites of a file: the file and the line, the function and the scope of the call.
  defp site_lines(sites) do
    Enum.map_join(sites, "\n", fn site ->
      "    #{site.file}:#{site.line} #{site.function}  #{site_scope(site)}"
    end)
  end

  # The scope of a call site, as the message shows it. The three states are three different facts
  # and the message must not confuse them: a call site with a `# scope-all:` comment is justified by
  # that comment; a call site with a `scope:` key and no comment is explicit, but the rule of the
  # ledger still needs the comment; a call site with NEITHER is a bare call that takes the default
  # of the write function (no check at all) and must be annotated before it belongs in the ledger.
  defp site_scope(site) do
    cond do
      site.justification != nil ->
        site.justification

      site.has_scope_key? ->
        "(an explicit scope: key, no # scope-all: comment: the rule of the ledger needs the comment too, so add one before touching the ledger)"

      true ->
        "(NO scope: key and NO # scope-all: comment: add one before touching the ledger)"
    end
  end
end
