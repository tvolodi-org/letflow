defmodule Letflow.Definitions.PromotionArtifact do
  @moduledoc """
  Plain structs (no `Ecto.Schema`, no DB backing) describing the input
  `Letflow.Definitions.apply_promotion_assertion_rerun/6` consumes — the artifact
  produced upstream (plan/digest computation, REQ-036) and replayed against an
  ephemeral REQ-039 sandbox. See
  `lib/letflow/design/req040-promotion-assertion-rerun.md` §5.

  Matches the `Letflow.SandboxPool.SandboxClaim`/`Letflow.SandboxPool.FixtureLoader.FixtureRow`
  nested-struct convention: small, non-persisted value types nested in one file.

  `fixtures` reuses `Letflow.SandboxPool.FixtureLoader.FixtureRow.t()` directly — the
  exact same struct `load_fixtures_only/3` already accepts — no field-for-field
  duplicate struct is introduced here.

  PROVENANCE (historical, not current decision authority):
  `candidate_definitions` is passed through unread by
  `apply_promotion_assertion_rerun/6`'s own default assertion-replay path — it exists
  as a stable extension point for a future, custom `assertion_evaluator` (design §0(a),
  §11 OQ-2). The default evaluator's traced function body never reads it either
  (confirmed against `assertion_rerun.zig`), so leaving it unread here is deliberate,
  not an oversight.
  """

  alias Letflow.SandboxPool.FixtureLoader.FixtureRow

  defmodule Assertion do
    @moduledoc """
    PROVENANCE (historical, not current decision authority):
    One assertion to replay: its stable `id` (used both in `failing_assertion_ids` on a
    failure and as the extension point a custom `assertion_evaluator` keys off of) and
    its `payload` -- the placeholder "result" text the default evaluator echoes back
    verbatim when non-empty (design §6): non-empty payload counts as a pass, empty
    counts as a fail (matching `assertion_rerun.zig`'s placeholder rule).
    """

    @enforce_keys [:id, :payload]
    defstruct [:id, :payload]

    @type t :: %__MODULE__{id: String.t(), payload: String.t()}
  end

  defmodule CandidateDefinition do
    @moduledoc """
    A candidate definition available to a custom `assertion_evaluator`, not read by
    the default one (see this file's moduledoc). Field shape mirrors what a
    process-definition candidate needs to be replayed against a sandbox: its
    `process_key`, `graph_json`, and `variable_schema`.
    """

    @enforce_keys [:process_key, :graph_json, :variable_schema]
    defstruct [:process_key, :graph_json, :variable_schema]

    @type t :: %__MODULE__{
            process_key: String.t(),
            graph_json: String.t(),
            variable_schema: String.t()
          }
  end

  @enforce_keys [
    :id,
    :assertions,
    :fixtures,
    :rng_seed,
    :non_deterministic_fields,
    :candidate_definitions
  ]
  defstruct [
    :id,
    :assertions,
    :fixtures,
    :rng_seed,
    :non_deterministic_fields,
    :candidate_definitions
  ]

  @type t :: %__MODULE__{
          id: String.t(),
          assertions: [Assertion.t()],
          fixtures: [FixtureRow.t()],
          # Upper 32 bits derive frozen_clock_ms (design §6 -- an explicit open
          # question, §11 OQ-3, not resolved here); the full
          # 64-bit value is passed through unmodified to `assertion_evaluator_fun`
          # as `rng_seed` and also reseeds this call's own `:rand` state before
          # each of the two replay passes per assertion.
          rng_seed: non_neg_integer(),
          # Dot-path strings, e.g. "metadata.timestamp" -- stripped from both
          # replay results before the byte-level double-run comparison (design §6.1).
          non_deterministic_fields: [String.t()],
          candidate_definitions: [CandidateDefinition.t()]
        }

  @doc """
  The artifact of a stored review (T-5450): built by the server from the review's own
  `serialised_plan`, one assertion per changed entry. Nothing of it comes from the caller, so a
  caller cannot make the rehearsal gate pass. A plan that cannot be read, or has no entry, has
  nothing to rehearse: `{:error, {:invalid_artifact, "plan"}}` (fail closed).

  No fixtures (the plan holds definition changes, not rows) and a seed derived from the review's
  digest, so a repeat run is the same run.
  """
  @spec from_plan(plan_digest :: String.t(), serialised_plan :: String.t()) ::
          {:ok, t()} | {:error, {:invalid_artifact, String.t()}}
  def from_plan(plan_digest, serialised_plan)
      when is_binary(plan_digest) and is_binary(serialised_plan) do
    case Jason.decode(serialised_plan) do
      {:ok, %{"entries" => [_ | _] = entries}} ->
        {:ok,
         %__MODULE__{
           id: plan_digest,
           assertions: Enum.map(entries, &entry_assertion/1),
           fixtures: [],
           rng_seed: plan_seed(plan_digest),
           non_deterministic_fields: [],
           candidate_definitions: []
         }}

      _unreadable_or_empty ->
        {:error, {:invalid_artifact, "plan"}}
    end
  end

  # An entry that carries no content (neither side) gets an empty payload, which fails.
  defp entry_assertion(%{"type" => type, "id" => id} = entry)
       when is_binary(type) and is_binary(id) do
    payload =
      case Map.get(entry, "after") || Map.get(entry, "before") do
        nil -> ""
        content -> Jason.encode!(%{"content" => content})
      end

    %Assertion{id: type <> ":" <> id, payload: payload}
  end

  defp entry_assertion(_malformed), do: %Assertion{id: "malformed_entry", payload: ""}

  defp plan_seed(plan_digest) do
    <<seed::unsigned-integer-size(64), _rest::binary>> = :crypto.hash(:sha256, plan_digest)
    seed
  end
end
