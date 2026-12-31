defmodule Letflow.Modules.Hr.ReasonSeal do
  @moduledoc """
  T-5451 (audit finding 31): the free-text reasons of a hiring (a step marked not needed, a
  cancelled hiring) are sensitive HR text, but the places that hold them -- the instance variables,
  the events and the audit entry -- are read without `:HrAccess`. They are stored ENCRYPTED there
  (AES-256-GCM) and opened only by the HR views, which the `:HrAccess` routes serve.

  The key is `HMAC-SHA256(:secrets_master_key, "letflow/hr-reason/v1")`, the derivation of
  `Letflow.Entities.Query.CursorSeal`. The associated data binds a sealed reason to its tenant
  schema, its instance and its slot, so a value copied elsewhere does not open. After a rotation of
  the master key an old reason reads as absent. A value without the marker is a reason written
  before this module and is returned as it is (those rows are not rewritten).
  """

  @label "letflow/hr-reason/v1"
  @marker "hr-sealed:v1:"
  @nonce_bytes 12
  @tag_bytes 16

  @doc "The stored form of `reason`."
  @spec seal(String.t(), String.t(), String.t(), String.t()) :: String.t()
  def seal(reason, prefix, instance_id, slot) when is_binary(reason) do
    nonce = :crypto.strong_rand_bytes(@nonce_bytes)

    {ciphertext, tag} =
      :crypto.crypto_one_time_aead(
        :aes_256_gcm,
        key(),
        nonce,
        reason,
        aad(prefix, instance_id, slot),
        true
      )

    @marker <> Base.url_encode64(nonce <> ciphertext <> tag, padding: false)
  end

  @doc "The reason of a stored value; `nil` when there is none or it does not open (INV-8)."
  @spec open(term(), String.t(), String.t(), String.t()) :: String.t() | nil
  def open(@marker <> token, prefix, instance_id, slot) do
    with {:ok, raw} <- Base.url_decode64(token, padding: false),
         size = byte_size(raw) - @nonce_bytes - @tag_bytes,
         true <- size >= 0,
         <<nonce::binary-size(@nonce_bytes), ciphertext::binary-size(^size),
           tag::binary-size(@tag_bytes)>> <- raw,
         plaintext when is_binary(plaintext) <-
           :crypto.crypto_one_time_aead(
             :aes_256_gcm,
             key(),
             nonce,
             ciphertext,
             aad(prefix, instance_id, slot),
             tag,
             false
           ) do
      plaintext
    else
      _ -> nil
    end
  end

  def open(value, _prefix, _instance_id, _slot) when is_binary(value), do: value
  def open(_value, _prefix, _instance_id, _slot), do: nil

  defp aad(prefix, instance_id, slot), do: Jason.encode!(["v1", prefix, instance_id, slot])

  defp key,
    do: :crypto.mac(:hmac, :sha256, Application.fetch_env!(:letflow, :secrets_master_key), @label)
end
