defmodule Letflow.Api.PermissionMatrixFilesTest do
  @moduledoc """
  T-4670, module independence slice 5 (`docs/bp/platform-module-independence.md` section 5): the
  golden is one file for the core and one file per module under `priv/permission_matrix/`, so a
  version bump of one module rewrites only its own file. Pure; reads the committed files.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.PermissionMatrix
  alias Letflow.Modules.Catalog

  @dir "priv/permission_matrix"
  @roles [:PLATFORM_ADMIN, :TENANT_ADMIN, :TASK_WORKER]

  defp matrix(modules, permissions, owned) do
    {:ok, matrix} =
      PermissionMatrix.build(@roles, permissions, %{
        allows?: fn role, _permission -> role != :TASK_WORKER end,
        core_allows?: fn role, _permission -> role != :TASK_WORKER end,
        module_permissions: owned,
        modules: modules,
        kinds: %{AOne: "ordinary", BOne: "restricted,concealed"}
      })

    matrix
  end

  defp sample(a_version \\ "1.0.0") do
    matrix(
      %{"a" => a_version, "b" => "2.0.0", "empty" => "0.1.0"},
      [:CoreRead, :CoreWrite, :AOne, :ATwo, :BOne],
      [{"a", [:AOne, :ATwo]}, {"b", [:BOne]}, {"empty", []}]
    )
  end

  defp committed do
    for path <- Path.wildcard(Path.join(@dir, "**/*.golden")),
        into: %{},
        do: {Path.relative_to(path, @dir), File.read!(path)}
  end

  describe "golden_files/1" do
    test "one file for the core and one per module, also for a module without permissions" do
      files = PermissionMatrix.golden_files(sample())

      assert files |> Map.keys() |> Enum.sort() == [
               "core.golden",
               "modules/a.golden",
               "modules/b.golden",
               "modules/empty.golden"
             ]
    end

    test "a file holds only the rows and kinds of its owner" do
      files = PermissionMatrix.golden_files(sample())

      {:ok, a} = PermissionMatrix.parse(files["modules/a.golden"])
      assert a.permissions == ["AOne", "ATwo"]
      assert a.modules == %{"a" => "1.0.0"}
      assert a.kinds == %{"AOne" => "ordinary"}

      {:ok, b} = PermissionMatrix.parse(files["modules/b.golden"])
      assert b.kinds == %{"BOne" => "restricted,concealed"}

      {:ok, core} = PermissionMatrix.parse(files["core.golden"])
      assert core.permissions == ["CoreRead", "CoreWrite"]
      assert core.modules == %{}
      assert core.kinds == %{}
    end

    test "a version bump of one module changes only that module's file" do
      before = PermissionMatrix.golden_files(sample("1.0.0"))
      bumped = PermissionMatrix.golden_files(sample("1.1.0"))

      changed = for {path, text} <- bumped, before[path] != text, do: path
      assert changed == ["modules/a.golden"]
    end

    test "a new permission of one module changes only that module's file" do
      before = PermissionMatrix.golden_files(sample())

      after_files =
        matrix(
          %{"a" => "1.0.0", "b" => "2.0.0", "empty" => "0.1.0"},
          [:CoreRead, :CoreWrite, :AOne, :ATwo, :BOne, :BTwo],
          [{"a", [:AOne, :ATwo]}, {"b", [:BOne, :BTwo]}, {"empty", []}]
        )
        |> PermissionMatrix.golden_files()

      changed = for {path, text} <- after_files, before[path] != text, do: path
      assert changed == ["modules/b.golden"]
    end
  end

  describe "join_files/1" do
    test "the split files joined equal the single matrix, byte for byte" do
      original = sample()

      assert {:ok, joined} =
               original |> PermissionMatrix.golden_files() |> PermissionMatrix.join_files()

      assert joined == original
      assert PermissionMatrix.render(joined) == PermissionMatrix.render(original)
    end

    test "a changed row in a module file makes the joined golden stale" do
      files =
        PermissionMatrix.golden_files(sample())
        |> Map.update!(
          "modules/b.golden",
          &String.replace(
            &1,
            "TASK_WORKER BOne false module:b -",
            "TASK_WORKER BOne true module:b core"
          )
        )

      {:ok, joined} = PermissionMatrix.join_files(files)

      assert {:error, {:golden_stale, %{added: ["TASK_WORKER BOne false module:b -"]}}} =
               PermissionMatrix.freshness(joined, sample())
    end

    test "a missing module file makes the joined golden stale" do
      files = PermissionMatrix.golden_files(sample()) |> Map.delete("modules/b.golden")
      {:ok, joined} = PermissionMatrix.join_files(files)
      assert {:error, {:golden_stale, _}} = PermissionMatrix.freshness(joined, sample())
    end

    test "without the core file there is no golden" do
      files = PermissionMatrix.golden_files(sample()) |> Map.delete("core.golden")

      assert PermissionMatrix.join_files(files) ==
               {:error, {:golden_file, "core.golden", :missing}}
    end

    test "a row of another owner is refused in a module file and in the core file" do
      files = PermissionMatrix.golden_files(sample())

      misfiled = Map.put(files, "modules/a.golden", files["modules/b.golden"])

      assert {:error, {:golden_file, "modules/a.golden", :wrong_owner}} =
               PermissionMatrix.join_files(misfiled)

      smuggled =
        Map.update!(
          files,
          "core.golden",
          &String.replace(&1, ~r/ core (core|-)$/m, " module:a \\1")
        )

      assert {:error, {:golden_file, "core.golden", :wrong_owner}} =
               PermissionMatrix.join_files(smuggled)
    end

    test "a kind line for a permission the file does not own is refused" do
      files =
        PermissionMatrix.golden_files(sample())
        |> Map.update!("modules/a.golden", &(&1 <> "# kind BOne=ordinary\n"))

      assert PermissionMatrix.join_files(files) ==
               {:error, {:golden_file, "modules/a.golden", :wrong_owner}}
    end

    test "a file that is neither core.golden nor modules/<id>.golden is refused" do
      files = PermissionMatrix.golden_files(sample())

      for name <- ["effective.golden", "other.golden", "modules/nested/x.golden"] do
        assert PermissionMatrix.join_files(Map.put(files, name, files["core.golden"])) ==
                 {:error, {:golden_file, name, :unexpected_file}}
      end
    end

    test "files that disagree about the roles are refused" do
      {:ok, short} =
        PermissionMatrix.build([:TENANT_ADMIN], [:BOne], %{
          allows?: fn _r, _p -> true end,
          core_allows?: fn _r, _p -> true end,
          module_permissions: [{"b", [:BOne]}],
          modules: %{"b" => "2.0.0"}
        })

      files =
        Map.put(
          PermissionMatrix.golden_files(sample()),
          "modules/b.golden",
          PermissionMatrix.render(short)
        )

      assert PermissionMatrix.join_files(files) ==
               {:error, {:golden_file, "modules/b.golden", :roles_mismatch}}
    end

    test "an unparsable file is named" do
      files = PermissionMatrix.golden_files(sample()) |> Map.put("modules/a.golden", "junk\n")

      assert PermissionMatrix.join_files(files) ==
               {:error, {:golden_file, "modules/a.golden", {:malformed_header, 1}}}
    end
  end

  describe "the committed files" do
    test "join, and are exactly the split of the joined matrix (nothing else is committed)" do
      files = committed()
      assert {:ok, joined} = PermissionMatrix.join_files(files)
      assert PermissionMatrix.golden_files(joined) == files
    end

    test "there is one file per production module, listing exactly the permissions it declares" do
      {:ok, joined} = PermissionMatrix.join_files(committed())

      production =
        Catalog.all_manifests()
        |> Map.new(&{&1.id, &1})
        |> Map.take(Map.keys(joined.modules))

      assert map_size(production) == map_size(joined.modules)

      for {id, manifest} <- production do
        {:ok, file} = PermissionMatrix.parse(committed()["modules/#{id}.golden"])

        assert file.permissions ==
                 manifest
                 |> Catalog.permissions_of()
                 |> Enum.map(&Atom.to_string/1)
                 |> Enum.sort(),
               id

        assert file.modules == %{id => manifest.version}, id
      end
    end
  end

  describe "the task's git baseline" do
    @describetag :tmp_dir

    defp git!(dir, args) do
      {out, 0} =
        System.cmd("git", ["-c", "user.name=t", "-c", "user.email=t@localhost"] ++ args,
          cd: dir,
          stderr_to_stdout: true
        )

      String.trim(out)
    end

    defp commit!(dir, files) do
      File.rm_rf!(Path.join(dir, @dir))

      for {name, text} <- files do
        path = Path.join([dir, @dir, name])
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, text)
      end

      git!(dir, ["add", "-A"])
      git!(dir, ["commit", "-q", "--allow-empty", "-m", "c"])
      %{ref: "x", ref_sha: git!(dir, ["rev-parse", "HEAD"])}
    end

    test "reads the split files, and the single file of a commit before the split", %{
      tmp_dir: dir
    } do
      git!(dir, ["init", "-q"])
      task = Mix.Tasks.Letflow.PermissionMatrix

      old = commit!(dir, %{"effective.golden" => PermissionMatrix.render(sample("0.9.0"))})
      assert task.baseline_at(old, dir) == {:ok, sample("0.9.0")}

      split = commit!(dir, PermissionMatrix.golden_files(sample()))
      assert task.baseline_at(split, dir) == {:ok, sample()}

      broken =
        commit!(dir, Map.put(PermissionMatrix.golden_files(sample()), "modules/a.golden", "x\n"))

      assert {:error, {:baseline_unparsable, "x", {:golden_file, "modules/a.golden", _}}} =
               task.baseline_at(broken, dir)
    end
  end
end
