defmodule Letflow.Modules.UninstallBindingsTest do
  @moduledoc """
  T-4877 (process binding B7, design `docs/bp/tenant-process-binding.md` section 5): U1 uninstalling a
  module deletes the bindings of its own process keys and nothing else (another key's binding and the
  copies stay).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.{
    Bindings,
    ProcessDefinition,
    ProcessDefinitionBinding,
    SolutionPackArtefactBase,
    SolutionPackInstall
  }

  alias Letflow.Modules.Installs
  alias Letflow.Repo
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @own_key "maintenance_work_order"
  @foreign_key "uninstall_bindings_test_foreign_key"

  defp copy!(prefix, name) do
    %ProcessDefinition{}
    |> Ecto.Changeset.change(%{
      name: name,
      version: "1",
      status: :active,
      graph: %{"nodes" => [], "edges" => []},
      created_by: Ecto.UUID.generate()
    })
    |> Repo.insert!(prefix: prefix)
  end

  defp insert_binding!(prefix, key, copy) do
    %ProcessDefinitionBinding{}
    |> Ecto.Changeset.change(%{
      standard_key: key,
      definition_id: copy.id,
      based_on_key: key,
      based_on_version: 1,
      changed_by: Ecto.UUID.generate(),
      changed_at: DateTime.utc_now(),
      reason: "test"
    })
    |> Repo.insert!(prefix: prefix)
  end

  defp tenant!(slug) do
    t = TenantFixture.provisioned_tenant!(slug_prefix: slug)
    tenant_id = t.tenant.id

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^tenant_id))
      Repo.delete_all(from(b in SolutionPackArtefactBase, where: b.tenant_id == ^tenant_id))
      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^tenant_id))
    end)

    t.schema_name
  end

  defp keys(prefix), do: prefix |> Bindings.list() |> Enum.map(& &1.standard_key)

  test "U1 uninstall deletes the module's keys' bindings and nothing else" do
    prefix = tenant!("b7-u1")
    actor = Ecto.UUID.generate()
    opts = [prefix: prefix, rationale: "test: b7"]

    install_all!(prefix, actor)

    own_copy = copy!(prefix, "own-copy")
    foreign_copy = copy!(prefix, "foreign-copy")
    insert_binding!(prefix, @own_key, own_copy)
    insert_binding!(prefix, @foreign_key, foreign_copy)
    assert Enum.sort(keys(prefix)) == Enum.sort([@own_key, @foreign_key])

    assert {:ok, _} = Installs.uninstall("maintenance", actor, opts)

    assert keys(prefix) == [@foreign_key]
    assert Repo.get(ProcessDefinition, own_copy.id, prefix: prefix)
    assert Repo.get(ProcessDefinition, foreign_copy.id, prefix: prefix)
  end

  test "U1b an uninstall writes one audit entry per deleted binding" do
    prefix = tenant!("b7-u1b")
    actor = Ecto.UUID.generate()
    install_all!(prefix, actor)
    insert_binding!(prefix, @own_key, copy!(prefix, "own-copy"))

    assert {:ok, _} = Installs.uninstall("maintenance", actor, prefix: prefix, rationale: "test")
    assert keys(prefix) == []

    %{rows: [[n]]} =
      Repo.query!(
        ~s|SELECT count(*) FROM "#{prefix}".audit_entries WHERE action = 'process_binding_changed' AND resource_id = $1|,
        [@own_key]
      )

    assert n == 1
  end

  # maintenance depends on other modules: install each missing dependency first (recursively).
  defp install_all!(prefix, actor, id \\ "maintenance") do
    case Installs.install(id, actor, prefix: prefix, rationale: "test: b7") do
      {:ok, _} ->
        :ok

      {:error, {:dependency_not_installed, dep}} ->
        install_all!(prefix, actor, dep)
        install_all!(prefix, actor, id)
    end
  end
end
