defmodule Letflow.Documents.PdfConverter.ComposeTest do
  @moduledoc """
  T-5384 (decision 0096): the converter is defined for QA only, pinned by digest, on a network with
  no way out and none to the host, with limits, and not started by a deploy. No database.
  """
  use ExUnit.Case, async: true

  @root Path.expand("../../../..", __DIR__)
  @override Path.join(@root, "deploy/docker-compose.qa.converter.yml")

  setup_all do
    {:ok, doc} = YamlElixir.read_from_file(@override)
    %{doc: doc, converter: doc["services"]["converter"]}
  end

  test "the image is pinned by digest", %{converter: c} do
    assert c["image"] =~ ~r|\Agotenberg/gotenberg:9\.\d+\.\d+@sha256:[0-9a-f]{64}\z|
  end

  test "the network has no way out, none to the host and no published port", %{
    doc: doc,
    converter: c
  } do
    assert c["networks"] == ["converter"]
    refute Map.has_key?(c, "ports")
    refute Map.has_key?(c, "network_mode")

    for name <- ["converter", "converter_app"] do
      network = doc["networks"][name]
      assert network["internal"] == true
      assert network["enable_ipv6"] == false
      assert network["driver_opts"]["com.docker.network.bridge.gateway_mode_ipv4"] == "isolated"
    end
  end

  test "the app and the converter share no network: only the relay joins the two", %{doc: doc} do
    services = doc["services"]
    assert services["app"]["networks"] == ["converter_app"]
    assert services["converter"]["networks"] == ["converter"]
    relay = services["converter-relay"]
    assert Enum.sort(relay["networks"]) == ["converter", "converter_app"]
    refute Map.has_key?(relay, "ports")
    assert relay["image"] =~ ~r|\Anginx:1\.\d+\.\d+-alpine@sha256:[0-9a-f]{64}\z|
    assert relay["profiles"] == ["converter"]
    assert relay["read_only"] == true
    assert relay["cap_drop"] == ["ALL"]
    assert relay["user"] == "101:101"

    assert relay["volumes"] == [
             "./deploy/converter-relay.conf:/etc/nginx/converter-relay.conf:ro"
           ]
  end

  test "the relay forwards to the converter only, with bounded connections and answers" do
    conf = File.read!(Path.join(@root, "deploy/converter-relay.conf"))
    code = conf |> String.split("\n") |> Enum.reject(&(String.trim(&1) =~ ~r/\A#/))
    code = Enum.join(code, "\n")

    assert Regex.scan(~r/proxy_pass\s+([^;]+);/, code, capture: :all_but_first) == [
             ["$converter"]
           ]

    assert code =~ "set $converter converter:3000;"
    assert Regex.scan(~r/listen\s+([^;]+);/, code, capture: :all_but_first) == [["3000"]]
    assert code =~ "limit_conn all 6;"
    assert code =~ "proxy_download_rate 1m;"
    refute code =~ "http {"
    refute code =~ "access_log"
  end

  test "no document outlives the container: read-only, working places in memory, no core", %{
    converter: c
  } do
    assert c["read_only"] == true
    assert [tmp, home] = c["tmpfs"]
    assert tmp =~ ~r|\A/tmp:.*size=256m|
    assert home =~ ~r|\A/home/gotenberg:.*uid=1001|
    refute Map.has_key?(c, "volumes")
    assert c["ulimits"]["core"] == 0
  end

  test "nothing the converter writes is kept as a log", %{converter: c} do
    assert c["logging"] == %{"driver" => "none"}
  end

  @tag :tmp_dir
  test "a converter that fails its health check 3 times in a row is killed", %{
    converter: c,
    tmp_dir: dir
  } do
    assert c["restart"] == "unless-stopped"
    ["CMD", "sh", "-c", script, name, target, _counter] = c["healthcheck"]["test"]
    # What the container passes: every process of the container.
    assert target == "-1"
    script = String.replace(script, "$$", "$")

    # A stand-in `curl` whose result the test chooses, and a throwaway process as the target:
    # the script is never run here with the container's own target.
    curl = Path.join(dir, "curl")
    up = Path.join(dir, "up")
    File.write!(curl, "#!/bin/sh\ntest -e '#{up}'\n")
    File.chmod!(curl, 0o755)
    counter = Path.join(dir, "failures")

    port =
      Port.open({:spawn_executable, System.find_executable("sleep")}, [:exit_status, args: ["60"]])

    {:os_pid, pid} = Port.info(port, :os_pid)

    check = fn ->
      {_, status} =
        System.cmd("sh", ["-c", script, name, Integer.to_string(pid), counter],
          env: [{"PATH", dir <> ":" <> System.get_env("PATH")}]
        )

      status
    end

    assert check.() == 1
    assert check.() == 1
    File.write!(up, "")
    assert check.() == 0
    File.rm!(up)
    assert check.() == 1
    assert check.() == 1
    refute_received {^port, {:exit_status, _}}
    assert check.() == 1
    assert_receive {^port, {:exit_status, status}}, 5_000
    assert status == 137
  end

  test "memory, processor, process and time limits are set", %{converter: c} do
    assert c["mem_limit"] == "1024m"
    assert c["memswap_limit"] == "1536m"
    assert c["cpus"] == 1.0
    assert c["pids_limit"] == 512
    assert c["environment"]["API_TIMEOUT"] == "60s"
    assert c["environment"]["API_BODY_LIMIT"] == "6MB"
  end

  test "a plain `up` does not start it", %{converter: c} do
    assert c["profiles"] == ["converter"]
  end

  test "the base QA and test compose files hold no converter" do
    for file <- ["deploy/docker-compose.qa.yml", "deploy/docker-compose.test.yml"] do
      refute File.read!(Path.join(@root, file)) =~ "gotenberg", file
    end
  end

  test "the QA deploy takes the override only with the host's marker file" do
    script = File.read!(Path.join(@root, "deploy/redeploy-qa.sh"))

    assert script =~
             ~s(if [[ -f "$APP_DIR/deploy/.pdf-converter-on" ]]; then\n  COMPOSE="$COMPOSE -f $APP_DIR/deploy/docker-compose.qa.converter.yml")

    refute script =~ "up -d converter"
  end
end
