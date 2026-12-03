defmodule Letflow.Modules.Stock.VoiceConfirmation do
  @moduledoc """
  T-3580: one row of the tenant table `stock_voice_confirmation` (POST BY VOICE). It stores the SHA-256
  of the one-time token, never the token. Every query passes the tenant `prefix` (INV-1).
  """
  use Ecto.Schema

  @primary_key {:id, :binary_id, autogenerate: false}
  schema "stock_voice_confirmation" do
    field(:user_id, :binary_id)
    field(:document_id, :binary_id)
    field(:content_hash, :string)
    field(:action, :string)
    field(:lang, :string)
    field(:token_hash, :string)
    field(:command_transcript, :string)
    field(:confirmation_transcript, :string)
    field(:by, :string)
    field(:expires_at, :utc_datetime_usec)
    field(:used_at, :utc_datetime_usec)
    field(:outcome, :string)
    field(:outcome_reason, :string)
    field(:inserted_at, :utc_datetime_usec)
  end
end
