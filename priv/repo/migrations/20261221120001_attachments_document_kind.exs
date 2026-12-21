# Letflow.Repo.Migrations.AttachmentsDocumentKind
#
# T-4907 (X4 slice P1, BP-STOCK-59; `docs/bp/stock/conclusions-x4-attachment.md` section 2.2): the
# attachment service takes a document (a PDF) as well as a picture.
#   attachment_blobs.content_type CHECK  -- also 'application/pdf' (a document blob has no width/height;
#                                          both columns are already nullable)
#   attachment_links.purpose CHECK       -- also 'scan'
#   attachment_links.file_name           -- new nullable column, the cleaned name of an uploaded document
#                                          (at most 255 code points; a label, never a path)
#
# No row changes: every stored picture row satisfies the wider checks and keeps file_name NULL.
#
# PLACEMENT: PER-TENANT (schema-per-tenant via `prefix()`).
#
# TENANT-SCOPED MIGRATION -- the `if prefix() do` guard is MANDATORY, and this file is registered in
# Letflow.TenantProvisioning's manifest (both halves are required). The only interpolated value is the
# trusted `prefix()` schema name, quoted as an identifier (INV-7). `down` restores the narrow checks and
# fails when a document row exists (a dev tool only).
defmodule Letflow.Repo.Migrations.AttachmentsDocumentKind do
  use Ecto.Migration

  def up do
    if prefix() do
      schema = prefix()

      execute(
        ~s|ALTER TABLE "#{schema}".attachment_blobs DROP CONSTRAINT IF EXISTS attachment_blobs_content_type_check|
      )

      execute("""
      ALTER TABLE "#{schema}".attachment_blobs
        ADD CONSTRAINT attachment_blobs_content_type_check
        CHECK (content_type IN ('image/jpeg','image/png','image/webp','application/pdf'))
      """)

      execute(
        ~s|ALTER TABLE "#{schema}".attachment_links DROP CONSTRAINT IF EXISTS attachment_links_purpose_check|
      )

      execute("""
      ALTER TABLE "#{schema}".attachment_links
        ADD CONSTRAINT attachment_links_purpose_check
        CHECK (purpose IN ('photo','evidence','file','screenshot','scan'))
      """)

      execute(
        ~s|ALTER TABLE "#{schema}".attachment_links ADD COLUMN IF NOT EXISTS file_name text|
      )

      execute("""
      ALTER TABLE "#{schema}".attachment_links
        ADD CONSTRAINT attachment_links_file_name_check
        CHECK (file_name IS NULL OR char_length(file_name) BETWEEN 1 AND 255)
      """)
    end
  end

  def down do
    if prefix() do
      schema = prefix()

      execute(
        ~s|ALTER TABLE "#{schema}".attachment_links DROP CONSTRAINT IF EXISTS attachment_links_file_name_check|
      )

      execute(~s|ALTER TABLE "#{schema}".attachment_links DROP COLUMN IF EXISTS file_name|)

      execute(
        ~s|ALTER TABLE "#{schema}".attachment_links DROP CONSTRAINT IF EXISTS attachment_links_purpose_check|
      )

      execute("""
      ALTER TABLE "#{schema}".attachment_links
        ADD CONSTRAINT attachment_links_purpose_check
        CHECK (purpose IN ('photo','evidence','file','screenshot'))
      """)

      execute(
        ~s|ALTER TABLE "#{schema}".attachment_blobs DROP CONSTRAINT IF EXISTS attachment_blobs_content_type_check|
      )

      execute("""
      ALTER TABLE "#{schema}".attachment_blobs
        ADD CONSTRAINT attachment_blobs_content_type_check
        CHECK (content_type IN ('image/jpeg','image/png','image/webp'))
      """)
    end
  end
end
