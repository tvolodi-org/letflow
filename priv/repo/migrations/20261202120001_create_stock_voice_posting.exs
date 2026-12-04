# Letflow.Repo.Migrations.CreateStockVoicePosting
#
# T-3580 (POST BY VOICE part A, owner D-232 / D-234): two per-tenant tables of module stock.
#
#   * `stock_voice_setting`: at most ONE row (unique index on `((true))`); `post_enabled` is the company
#     switch for voice posting. No row means OFF (the default); turning it ON is an operator step.
#   * `stock_voice_confirmation`: one row per post-intent. It holds only the SHA-256 of the one-time
#     token (never the token), the user, the document, the hash of the stored content, the action, the
#     expiry, the use mark and the stored outcome. Transcripts are kept only when they equal a grammar
#     phrase (the command, the confirmation word); no audio is stored anywhere.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`); no tenant_id column (0006 D2).
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is
# registered in Letflow.TenantProvisioning's manifest (both halves are required). The only
# interpolated value is the trusted `prefix()` schema name, quoted as an identifier (INV-7).
defmodule Letflow.Repo.Migrations.CreateStockVoicePosting do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute("""
      CREATE TABLE "#{schema}".stock_voice_setting (
        id uuid PRIMARY KEY,
        post_enabled boolean NOT NULL DEFAULT false,
        changed_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX stock_voice_setting_single_index ON "#{schema}".stock_voice_setting ((true))|
      )

      execute("""
      CREATE TABLE "#{schema}".stock_voice_confirmation (
        id uuid PRIMARY KEY,
        user_id uuid NOT NULL,
        document_id uuid NOT NULL,
        content_hash text NOT NULL,
        action text NOT NULL CHECK (action IN ('post')),
        lang text NOT NULL,
        token_hash text NOT NULL,
        command_transcript text,
        confirmation_transcript text,
        by text CHECK (by IN ('voice', 'button')),
        expires_at timestamptz NOT NULL,
        used_at timestamptz,
        outcome text,
        outcome_reason text,
        inserted_at timestamptz NOT NULL
      )
      """)

      execute(
        ~s|CREATE UNIQUE INDEX stock_voice_confirmation_token_index ON "#{schema}".stock_voice_confirmation (token_hash)|
      )

      execute(
        ~s|CREATE INDEX stock_voice_confirmation_open_index ON "#{schema}".stock_voice_confirmation (user_id) WHERE used_at IS NULL|
      )
    end
  end

  def down do
    if prefix() do
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."stock_voice_confirmation"|)
      execute(~s|DROP TABLE IF EXISTS "#{prefix()}"."stock_voice_setting"|)
    end
  end
end
