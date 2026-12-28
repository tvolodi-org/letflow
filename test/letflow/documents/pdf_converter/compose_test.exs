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
    network = doc["networks"]["converter"]
    assert network["internal"] == true
    assert network["enable_ipv6"] == false

    assert network["driver_opts"]["com.docker.network.bridge.gateway_mode_ipv4"] == "isolated"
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
