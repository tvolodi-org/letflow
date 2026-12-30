defmodule Letflow.Test.ModuleRouteRule do
  @moduledoc """
  T-5422: the rule that stands in place of a pinned route count. A module's route policies (the
  manifest's own plus the rows of its `access.json`) are exactly the routes its router declares,
  each once and with the same permission. It breaks on a route without a policy, a policy without a
  route and a wrong permission, and not on a route that is added correctly.
  """

  import ExUnit.Assertions

  @spec assert_policies_match_router(module()) :: :ok
  def assert_policies_match_router(module) do
    policies = Letflow.Modules.Catalog.route_policies_of(module.manifest())
    declared = module.router().__authz_routes__()

    assert policies != []
    assert policies -- Enum.uniq(policies) == [], "a route policy is listed twice"
    assert policies -- declared == [], "a policy with no such route in the router"
    assert declared -- policies == [], "a route of the router with no policy"
    :ok
  end
end
