defmodule Letflow.Modules.ManifestHash do
  @moduledoc """
  A deterministic digest of the part of a module manifest that decides what a
  module's registered write handlers may do (GH #2590 / REQ-501 R1, design
  `lib/letflow/design/gh2590-req501-module-write-handlers.md` section 4.1).

  Pure: a function of the manifest map alone (no clock, no environment, no
  state). `compute/1` is called per use; the manifest is a small map, so no
  cache (no ETS, no `:persistent_term`; REQ-045 spirit) is kept.

  ## Hashed surface

  `id`, `version`, the sorted `manages_entity_types`, the `scope_declarations` map (REQ-518;
  only when the key is present, so existing hashes are unchanged), the sorted `reference_targets` list (REQ-636, only when present), the whole `ledger` registration
  map (REQ-684, again only when present: ledger ids, slots, causes, key bounds, permission atoms,
  scope slot, lateness, aliases, units, policy module and function), and per write handler
  (sorted by `name`) `name`, `inspect(module)`, the function name, the sorted
  unique `targets`, `args` and, only for a posting handler, `posts_ledger`. It does NOT cover permissions, routes,
  settings, pack content or handler CODE: a change of handler behaviour
  without a manifest change is not detected, so the discipline is to bump
  `:version` whenever handler code changes.

  D-204 adds the four MODULE-FAMILY fields of a write handler (its
  `permission`, `outputs`, `idempotency_inputs` and `side_effect_classes`), each
  covered only when the handler declares it: a handler that is no catalogue
  entry keeps its hash, and a handler that is one has its permission, its
  contract and its side-effect classes inside the hash, because those decide
  what the call may do.

  **A matching hash is NOT proof of behaviour.** Equal hashes mean "the same declared
  surface", nothing about what a handler (or a permission, route or setting) does. Do not
  treat a stamp comparison as a behavioural guarantee (security review F3 of R1).

  ## Canonical form

  Same algorithm as `Letflow.Definitions.PromotionDigest`'s canonicalisation:
  object keys sorted, arrays keep order, atoms by `Atom.to_string/1`, tuples as
  lists; then `Jason.encode!/1`, SHA-256, lowercase hex (64 chars). R1 computes
  the value; R2 records it (`tenant_modules.manifest_hash` and the owner stamp of the pack's
  process definitions); comparing it is R3 onwards.
  """

  alias Letflow.Modules.Module
  alias Letflow.Modules.WriteHandlerSpec

  @doc "Lowercase hex SHA-256 over the canonical JSON of the manifest's hashed surface."
  @spec compute(Module.manifest()) :: String.t()
  def compute(manifest) when is_map(manifest) do
    manifest
    |> surface()
    |> canonicalize()
    |> Jason.encode!()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp surface(manifest) do
    base = %{
      "id" => Map.get(manifest, :id),
      "version" => Map.get(manifest, :version),
      "manages_entity_types" => manifest |> Map.get(:manages_entity_types, []) |> sorted_list(),
      "write_handlers" =>
        manifest
        |> Map.get(:write_handlers, [])
        |> handler_list()
        |> Enum.map(&handler_surface/1)
        |> Enum.sort_by(fn %{"name" => name} -> inspect(name) end)
    }

    # REQ-518: covered only when present, so every existing module hash is unchanged.
    base =
      case Map.fetch(manifest, :scope_declarations) do
        {:ok, decls} -> Map.put(base, "scope_declarations", decls)
        :error -> base
      end

    # REQ-684 (decision 0073): the whole `:ledger` registration map, again only when present.
    base =
      case Map.fetch(manifest, :ledger) do
        {:ok, ledger} -> Map.put(base, "ledger", ledger)
        :error -> base
      end

    # REQ-636 (decision 0070 slice C): the reference targets, sorted, again only when present.
    case Map.fetch(manifest, :reference_targets) do
      {:ok, targets} -> Map.put(base, "reference_targets", sorted_list(targets))
      :error -> base
    end
  end

  defp handler_list(handlers) when is_list(handlers), do: handlers
  defp handler_list(_other), do: []

  defp handler_surface(%WriteHandlerSpec{} = handler) do
    {module, fun} =
      case Map.get(handler, :function) do
        {m, f} -> {m, f}
        other -> {other, nil}
      end

    base = %{
      "name" => Map.get(handler, :name),
      "module" => inspect(module),
      "function" => fun,
      "targets" => handler |> Map.get(:targets, []) |> sorted_list() |> Enum.uniq(),
      "args" => Map.get(handler, :args, %{})
    }

    # REQ-684: covered only for a posting handler, so every existing handler hash is unchanged.
    base =
      case Map.get(handler, :posts_ledger) do
        nil -> base
        name -> Map.put(base, "posts_ledger", name)
      end

    # REQ-829: the read list, only when non-empty (a handler that reads nothing is unchanged).
    base =
      case Map.get(handler, :reads) do
        [_ | _] = reads -> Map.put(base, "reads", sorted_list(reads))
        _none -> base
      end

    # REQ-902: the document-read flag, only when true (a handler that reads no documents is unchanged).
    base =
      if Map.get(handler, :reads_documents) == true,
        do: Map.put(base, "reads_documents", true),
        else: base

    # T-3095: the document types the handler may create and issue, only when non-empty.
    base =
      case Map.get(handler, :issues_documents) do
        [_ | _] = types -> Map.put(base, "issues_documents", sorted_list(types))
        _none -> base
      end

    # G2: the update allow-list, again only when present (a handler that updates nothing is unchanged).
    base =
      case Map.get(handler, :updates) do
        updates when is_map(updates) and map_size(updates) > 0 ->
          Map.put(
            base,
            "updates",
            Map.new(updates, fn {type, fields} -> {type, sorted_list(fields)} end)
          )

        _none ->
          base
      end

    with_catalogue_fields(base, handler)
  end

  defp handler_surface(other), do: %{"name" => inspect(other)}

  # D-204: the four catalogue fields of the module family, each only when
  # present (a handler that is no catalogue entry keeps its hash). They decide
  # what the call may do (its permission, its outputs, its idempotency key and
  # its side-effect classes), so a change of one changes the hash.
  defp with_catalogue_fields(base, handler) do
    base =
      case Map.get(handler, :permission) do
        nil -> base
        permission -> Map.put(base, "permission", permission)
      end

    base =
      case Map.get(handler, :outputs) do
        [_ | _] = outputs ->
          Map.put(base, "outputs", Enum.sort_by(outputs, &Map.get(&1, :name, "")))

        _none ->
          base
      end

    base =
      case Map.get(handler, :idempotency_inputs) do
        [_ | _] = inputs -> Map.put(base, "idempotency_inputs", sorted_list(inputs))
        _none -> base
      end

    case Map.get(handler, :side_effect_classes) do
      [_ | _] = classes ->
        Map.put(
          base,
          "side_effect_classes",
          classes |> Enum.map(&Atom.to_string/1) |> Enum.sort()
        )

      _none ->
        base
    end
  end

  defp sorted_list(list) when is_list(list), do: Enum.sort(list)
  defp sorted_list(other), do: other

  defp canonicalize(value) when is_map(value) do
    value
    |> Enum.map(fn {key, val} -> {key_string(key), canonicalize(val)} end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Jason.OrderedObject.new()
  end

  defp canonicalize(value) when is_list(value), do: Enum.map(value, &canonicalize/1)
  defp canonicalize(value) when is_tuple(value), do: value |> Tuple.to_list() |> canonicalize()

  defp canonicalize(value) when is_atom(value) and not is_boolean(value) and not is_nil(value),
    do: Atom.to_string(value)

  defp canonicalize(value), do: value

  defp key_string(key) when is_binary(key), do: key
  defp key_string(key) when is_atom(key), do: Atom.to_string(key)
  defp key_string(key), do: inspect(key)
end
