defmodule Letflow.Modules.Hr.ReasonSealTest do
  @moduledoc "T-5451: `lib/letflow/modules/hr/reason_seal.ex`, the sealed hiring reasons."
  use ExUnit.Case, async: true

  alias Letflow.Modules.Hr.ReasonSeal

  test "a sealed reason opens only for its tenant, instance and slot" do
    sealed = ReasonSeal.seal("private", "tenant_a", "i1", "cancel")

    refute sealed =~ "private"
    assert ReasonSeal.open(sealed, "tenant_a", "i1", "cancel") == "private"
    assert ReasonSeal.open(sealed, "tenant_b", "i1", "cancel") == nil
    assert ReasonSeal.open(sealed, "tenant_a", "i2", "cancel") == nil
    assert ReasonSeal.open(sealed, "tenant_a", "i1", "contract") == nil
  end

  test "an old plain value is returned, a broken one is nil" do
    assert ReasonSeal.open("old reason", "t", "i", "cancel") == "old reason"
    assert ReasonSeal.open("hr-sealed:v1:%%%", "t", "i", "cancel") == nil
    assert ReasonSeal.open("hr-sealed:v1:AAAA", "t", "i", "cancel") == nil
    assert ReasonSeal.open(nil, "t", "i", "cancel") == nil
  end
end
