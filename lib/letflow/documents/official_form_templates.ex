defmodule Letflow.Documents.OfficialFormTemplates do
  @moduledoc """
  Per-tenant company templates (docx) of the official print forms, slice S4a of decision 0089 D5
  (T-1982): storage, versions, rollback and audit. The routes (`Letflow.Routers.Documents`) and the
  permission `:OfficialFormTemplatesManage` are S4b (T-2003), preview is S4c (T-2004, `FormTemplate.preview/4`). The print path (S3, T-1985) reads it through `active_for_print/3` and `print_docx/5`.

  A template is one stored docx for a `(form_id, locale)` pair with a status
  `draft -> active -> retired` (a draft may also be discarded: `draft -> retired`). `upload/4`
  runs `Letflow.Documents.FormTemplate.check/3` (S1) and stores only the bytes that check writes
  out, never the raw upload (0089 D4, one parse); a refused upload writes nothing. `activate/5`
  turns a draft into the one active row of its pair and retires the previous active row in the
  same transaction (`reason_code "superseded"`); `retire/4` retires a draft or an active row;
  `rollback/5` inserts a new version, already active, that copies the bytes of a template that was
  once active and records it in `rollback_of`. The source row is never changed. The bytes of a row
  never change at all and no row is deleted (database trigger).

  Activation and rollback run the S1 check again on the stored bytes, so a template that a later
  release made outdated cannot be activated; a refusal leaves everything as it was. The same check
  runs on every docx print (`print_docx/5`, S3): a copy that no longer passes falls back to the
  standard layout (REQ-943, `{:fallback, codes}`), which the answer names and the audit keeps once
  per template per UTC day. A copy that cannot be checked at all (the scan is unavailable) is an
  error and the standard layout is not printed in its place. `own_state/4` asks the same question for the PDF path without filling.

  Every row remembers the standard it was made from (`standard_version`, REQ-944 part 2): the
  64-character SHA-256 of the starter bytes of the form, or `"unknown"`. One rule writes it and the
  tenant never supplies it. `copy_default/5` writes the standard of today (`standard_version/1`);
  `upload/4` writes the value of the newest row of the same pair (highest `version_no`, whatever its
  status), read under the pair lock, so a new upload continues that lineage, and a pair with no
  earlier row writes the standard of today; `rollback/5` copies the value of the source row.
  `activate/5` and `retire/4` leave it as it was.

  One administrator is enough (owner checklist item 10): activation does not need a second person.
  The audit row records `self_activated` (the actor created the template) instead (item 9).

  Every function takes the tenant schema name `prefix` first (INV-1, INV-6), reads only the atom
  keys documented per function from `attrs` (a `tenant_id`, `version_no`, `status` or `created_by`
  in `attrs` is ignored by construction), and answers an absent id, a malformed id and (by prefix)
  another tenant's row identically: `{:error, :not_found}` (INV-5).

  Each successful write call writes exactly one audit row in the same transaction
  (`document.official_form_template_uploaded`, `_activated`, `_retired`, `_rolled_back`). The
  `after_state` keys are exactly `template_id`, `form`, `locale`, `version_no`, `sha256`,
  `actor_id`, `reason_code`, `rollback_of`, `superseded_id`, `self_activated`: never the bytes, the
  structure summary or any text of the template (0089 D5, decision 0056 D9). The implicit
  retirement of the superseded row writes no audit row of its own. A refused write call writes none.
  A print writes a row only when it falls back (`document.official_form_template_fallback`): the
  same keys plus `codes` (the refusal codes), with the caller of the print as the actor, at most
  one per template per UTC day (none, and a warning, when no actor was passed).
  Lock order: the template row (`FOR UPDATE`), the per-pair advisory lock, then the audit chain
  row inside `Letflow.Audit.insert_entry/3` (the fallback row takes the pair lock and the chain
  row only, so two prints of one day cannot both write). `retire/4` takes no pair lock: the supersede update of
  `activate/5` and `rollback/5` is conditional on `status = 'active'`, so the two never act on a
  row the other already retired, and no lock cycle exists. `Audit.insert_entry/3` raises on a
  database failure; the transaction rolls back and the raise propagates.
  """

  import Ecto.Query

  require Logger

  alias Letflow.Documents.CompanyFacts
  alias Letflow.Audit
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate
  alias Letflow.Documents.OfficialFormTemplate
  alias Letflow.Documents.ShippedTemplate
  alias Letflow.Documents.TemplateConstants
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @locales ~w(default ru kk)
  @reason_code_re ~r/^[a-z][a-z0-9_]{0,63}$/

  @type refusal :: FormTemplate.refusal()
  @type error ::
          {:error, :not_found | :invalid_schema_name}
          | {:error,
             {:unprocessable,
              :unknown_form
              | :invalid_locale
              | :invalid_actor
              | :invalid_reason_code
              | :invalid_bytes}}
          | {:error, {:refused, [refusal()]}}
          | {:error, {:conflict, :not_a_draft | :not_retirable | :not_rollbackable}}

  @pdf_failures [:pdf_busy, :pdf_unavailable, :pdf_not_possible, :pdf_converter_fault]

  @doc """
  Copies the shipped default of a form into the company's own draft template (BP-PLATFORM-38,
  T-4218): the starter built from the shipped layout goes through `upload/4`, so the copy enters
  the normal draft, activate, retire life cycle. A form the country has no default for is
  `{:error, :not_found}`. The default itself is compiled data and has no write path. The copy
  stores the standard of today in `standard_version`.
  """
  @spec copy_default(String.t(), String.t(), term(), term(), String.t()) ::
          {:ok, %OfficialFormTemplate{}} | error()
  def copy_default(prefix, form, locale, actor_id, country) do
    if is_binary(form) and form in Letflow.CountryPack.print_forms(country) do
      case FormTemplate.starter(form) do
        {:ok, bytes} ->
          insert_draft(
            prefix,
            %{form: form, locale: locale, bytes: bytes},
            actor_id,
            [],
            {:explicit, standard_string(form)}
          )

        {:error, refusals} ->
          {:error, {:refused, refusals}}
      end
    else
      {:error, :not_found}
    end
  end

  @doc """
  The SHA-256 (lower-case hex) of the starter bytes of `form` as shipped, `{:ok, hex}`, or
  `:unknown` when the starter is refused. Memoised per form: the starter is compiled data.
  """
  @spec standard_version(term()) :: {:ok, String.t()} | :unknown
  def standard_version(form) when is_binary(form) do
    key = {__MODULE__, :standard_version, form}

    case :persistent_term.get(key, :none) do
      :none ->
        value =
          case FormTemplate.starter(form) do
            {:ok, bytes} -> {:ok, Base.encode16(:crypto.hash(:sha256, bytes), case: :lower)}
            _ -> :unknown
          end

        :persistent_term.put(key, value)
        value

      value ->
        value
    end
  end

  def standard_version(_form), do: :unknown

  @doc """
  True only when `stored` is a 64-hex standard version and the standard of `form` as shipped
  today is known and differs from it. `"unknown"`, equal values and a form with no starter
  are false: the platform cannot tell whether the standard moved (REQ-944 part 3).
  """
  @spec standard_outdated?(term(), term()) :: boolean()
  def standard_outdated?(form, stored) when is_binary(stored) do
    if Regex.match?(~r/\A[0-9a-f]{64}\z/, stored) do
      case standard_version(form) do
        {:ok, hex} -> hex != stored
        :unknown -> false
      end
    else
      false
    end
  end

  def standard_outdated?(_form, _stored), do: false

  defp standard_string(form) do
    case standard_version(form) do
      {:ok, hex} -> hex
      :unknown -> "unknown"
    end
  end

  @doc """
  Stores a new draft. `attrs`: `:form` (one of `FormPrint.forms/0`), `:locale` (`default`, `ru`,
  `kk`), `:bytes` (the uploaded docx). The caller is `created_by`. `opts` go to
  `FormTemplate.check/3`. `standard_version` is never read from `attrs`: the draft inherits the
  value of the newest row of the same pair, and a pair with no row stores the standard of today.
  """
  @spec upload(String.t(), map(), term(), keyword()) :: {:ok, %OfficialFormTemplate{}} | error()
  def upload(prefix, attrs, actor_id, opts \\ []) when is_binary(prefix) and is_map(attrs) do
    insert_draft(prefix, attrs, actor_id, opts, :inherit)
  end

  defp insert_draft(prefix, attrs, actor_id, opts, standard)
       when is_binary(prefix) and is_map(attrs) do
    form = Map.get(attrs, :form)
    locale = Map.get(attrs, :locale)
    bytes = Map.get(attrs, :bytes)

    with {:ok, actor_id} <- validate_actor(actor_id),
         :ok <- validate_form(form),
         :ok <- validate_locale(locale),
         :ok <- validate_bytes(bytes),
         {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, result} <-
           check(form, bytes, Keyword.put(opts, :constants, TemplateConstants.for_print(prefix))) do
      now = DateTime.utc_now()

      Repo.transaction(fn ->
        lock_pair(prefix, form, locale)
        standard_version = resolve_standard(prefix, form, locale, standard)

        row =
          Repo.insert!(
            %OfficialFormTemplate{
              id: Ecto.UUID.generate(),
              standard_version: standard_version,
              tenant_id: tenant_id,
              form_id: form,
              locale: locale,
              version_no: next_version(prefix, form, locale),
              status: "draft",
              content: result.bytes,
              byte_size: byte_size(result.bytes),
              sha256: result.sha256,
              summary: result.summary,
              created_by: actor_id,
              inserted_at: now,
              updated_at: now
            },
            prefix: prefix
          )

        write_event(:uploaded, prefix, row, actor_id, %{})
        row
      end)
    end
  end

  @doc "Activates a draft. `attrs`: `:reason_code` (format only). `opts` go to the S1 re-check."
  @spec activate(String.t(), term(), map(), term(), keyword()) ::
          {:ok, %OfficialFormTemplate{}} | error()
  def activate(prefix, id, attrs, actor_id, opts \\ []) when is_binary(prefix) do
    with {:ok, code} <- validate_reason(attrs),
         {:ok, actor_id} <- validate_actor(actor_id),
         {:ok, _tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, id} <- cast_id(id) do
      Repo.transaction(fn ->
        case do_activate(prefix, id, code, actor_id, opts) do
          {:ok, row} -> row
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @doc "Retires a draft or an active template. `attrs`: `:reason_code` (format only)."
  @spec retire(String.t(), term(), map(), term()) :: {:ok, %OfficialFormTemplate{}} | error()
  def retire(prefix, id, attrs, actor_id) when is_binary(prefix) do
    with {:ok, code} <- validate_reason(attrs),
         {:ok, actor_id} <- validate_actor(actor_id),
         {:ok, _tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, id} <- cast_id(id) do
      Repo.transaction(fn ->
        case do_retire(prefix, id, code, actor_id) do
          {:ok, row} -> row
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @doc """
  Rolls back to a retired template that was once active: inserts a new active version with its
  bytes. The new row copies the `standard_version` of the source row (also `"unknown"`). `attrs`: `:reason_code` (format only). `opts` go to the S1 re-check.
  """
  @spec rollback(String.t(), term(), map(), term(), keyword()) ::
          {:ok, %OfficialFormTemplate{}} | error()
  def rollback(prefix, id, attrs, actor_id, opts \\ []) when is_binary(prefix) do
    with {:ok, code} <- validate_reason(attrs),
         {:ok, actor_id} <- validate_actor(actor_id),
         {:ok, _tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, id} <- cast_id(id) do
      Repo.transaction(fn ->
        case do_rollback(prefix, id, code, actor_id, opts) do
          {:ok, row} -> row
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @doc "One template with its bytes."
  @spec get(String.t(), term()) :: {:ok, %OfficialFormTemplate{}} | {:error, :not_found}
  def get(prefix, id) when is_binary(prefix) do
    with {:ok, id} <- cast_id(id),
         %OfficialFormTemplate{} = row <- Repo.get(OfficialFormTemplate, id, prefix: prefix) do
      {:ok, row}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  The active template that a print of `form` in `lang` (`ru` or `kk`) uses (0089 D5, S3, T-1985): the
  active row of that language, else the active `default` row, else `:none`. One query in the tenant
  schema `prefix` (INV-1); the partial unique index allows at most one active row per pair, so at
  most two rows come back. Drafts and retired rows are never returned.
  """
  @spec active_for_print(String.t(), String.t(), String.t()) ::
          {:ok, %{id: term(), locale: String.t(), version_no: integer(), content: binary()}}
          | :none
  def active_for_print(prefix, form, lang)
      when is_binary(prefix) and is_binary(form) and is_binary(lang) do
    rows =
      Repo.all(
        from(t in OfficialFormTemplate,
          where: t.form_id == ^form and t.status == "active" and t.locale in ^[lang, "default"],
          select: map(t, [:id, :locale, :version_no, :content])
        ),
        prefix: prefix
      )

    case Enum.find(rows, &(&1.locale == lang)) || Enum.find(rows, &(&1.locale == "default")) do
      nil -> :none
      row -> {:ok, row}
    end
  end

  @doc """
  The active rows of the forms, by form and by locale: `%{form => %{locale => id}}` (T-5464).

  One query in the tenant schema (INV-1); drafts and retired rows are never returned. The
  print of a form reads the row of its language, else the row of `default` (the rule of
  `active_for_print/3`); this list is what tells the two apart: a form whose copy is the
  `default` row is ONE file for every language, a form with a row per language is a file
  per language.
  """
  @spec active_rows(String.t(), [String.t()]) :: %{String.t() => %{String.t() => term()}}
  def active_rows(prefix, forms) when is_binary(prefix) and is_list(forms) do
    Repo.all(
      from(t in OfficialFormTemplate,
        where: t.form_id in ^forms and t.status == "active",
        select: map(t, [:form_id, :locale, :id])
      ),
      prefix: prefix
    )
    |> Enum.group_by(& &1.form_id, fn row -> {row.locale, row.id} end)
    |> Map.new(fn {form, pairs} -> {form, Map.new(pairs)} end)
  end

  @doc """
  The docx of `form` from the company template (0089 D5, S3, T-1985; fallback REQ-943).
  `:standard` when no template is active (the caller prints the platform form). Otherwise the
  stored bytes go through `FormTemplate.fill/5`, which runs the whole upload check again. A copy
  that passes gives `{:ok, bytes}`. A copy the check refuses (a later release made it outdated, or
  a newer signature flags it) gives `{:fallback, codes}`, the unique refusal codes: the caller
  prints the standard layout and says so. A scanner outage (every code `:scan_unavailable`) answers
  `{:error, :form_template_unavailable}` and nothing is printed, because the platform does not know
  whether the file is safe; so does a failure to write the package (a raise of the XML writer is
  not caught). Each refusal writes one warning line with codes, ids and numbers only, never a
  template name, text or byte. A print that does not fall back writes no audit row; a fallback
  writes one per template per UTC day (see the moduledoc). `opts`: `:actor_id` (the user id of the
  caller, the actor of that row), `:localize` (`lang -> data`, for `name.kk` / `name.ru`),
  `:scanner`, `:catalog` (test seams), `:now` (test seam: the
  clock that decides the UTC day), `:fill_with` (T-5472: the step that fills the template, in the
  shape of `FormTemplate.fill/5`, which is the default; the print engine passes the one that also
  converts to PDF, so the PDF is made from the same file).

  A language the form has no catalog text for is refused with `{:error, :lang_not_supported}`
  (the company template of a form serves every language of that form, but it is never filled
  with words of a language the form does not have).
  """
  @spec print_docx(String.t(), String.t(), map(), String.t(), keyword()) ::
          :standard
          | {:ok, binary()}
          | {:fallback, [atom()]}
          | {:error, :form_template_unavailable | :lang_not_supported | FormPrint.pdf_failure()}
  def print_docx(prefix, form, data, lang, opts \\ []) do
    case active_for_print(prefix, form, lang) do
      :none ->
        :standard

      {:ok, row} ->
        # The company facts of the one engine path, for every language the template asks for.
        data = CompanyFacts.add(prefix, data, lang)
        opts = localize_with_company(prefix, opts)

        fill = Keyword.get(opts, :fill_with, &FormTemplate.fill/5)

        case fill.(
               form,
               row.content,
               data,
               lang,
               Keyword.take(opts, [:scanner, :catalog, :localize]) ++
                 [constants: TemplateConstants.for_print(prefix)]
             ) do
          {:ok, bin} ->
            {:ok, bin}

          {:error, :lang_not_supported} ->
            {:error, :lang_not_supported}

          {:error, reason} = error when reason in @pdf_failures ->
            error

          {:error, [_ | _] = refusals} ->
            codes = refusals |> Enum.map(& &1.code) |> Enum.uniq()
            log_refused(form, row, Enum.map_join(codes, ",", &Atom.to_string/1))

            if scan_unavailable?(codes) do
              {:error, :form_template_unavailable}
            else
              audit_fallback(prefix, row, codes, opts)
              {:fallback, codes}
            end

          {:error, _other} ->
            log_refused(form, row, "write_failed")
            {:error, :form_template_unavailable}
        end
    end
  end

  defp localize_with_company(prefix, opts) do
    case Keyword.get(opts, :localize) do
      nil -> opts
      localize -> Keyword.put(opts, :localize, &CompanyFacts.add(prefix, localize.(&1), &1))
    end
  end

  @doc """
  The docx of the SHIPPED Word template of `form` (T-5358): the same path as a company copy (the
  company facts, `name.kk` / `name.ru`, the constants), on the platform's own file. `prefix` nil
  (no tenant) fills without facts and constants.
  """
  @spec print_shipped(String.t() | nil, String.t(), map(), String.t(), keyword()) ::
          {:ok, binary()}
          | {:error, :form_template_unavailable | :lang_not_supported | FormPrint.pdf_failure()}
  def print_shipped(prefix, form, data, lang, opts \\ []) do
    {data, opts, constants} =
      if prefix,
        do:
          {CompanyFacts.add(prefix, data, lang), localize_with_company(prefix, opts),
           TemplateConstants.for_print(prefix)},
        else: {data, opts, %{}}

    {:ok, bytes} = ShippedTemplate.bytes(form)

    fill_opts =
      Keyword.take(opts, [:catalog, :localize]) ++
        [scanner: ShippedTemplate, constants: constants]

    fill = Keyword.get(opts, :fill_with, &FormTemplate.fill/5)

    case fill.(form, bytes, data, lang, fill_opts) do
      {:ok, bin} ->
        {:ok, bin}

      {:error, :lang_not_supported} = error ->
        error

      {:error, reason} = error when reason in @pdf_failures ->
        error

      {:error, _} ->
        Logger.warning("shipped form template not filled: form=#{form}")
        {:error, :form_template_unavailable}
    end
  end

  @doc """
  The state of the company's own copy that a print of `form` in `lang` would use (REQ-943), for the
  PDF path, which never uses its bytes (0089 D6): `:none` (no active copy), `:usable`, `:outdated`
  or `:unknown` (the scan is unavailable). The check runs only when an active copy exists. Writes
  nothing. `opts`: `:scanner`, `:catalog` (test seams).
  """
  @spec own_state(String.t(), String.t(), String.t(), keyword()) ::
          :none | :usable | :outdated | :unknown
  def own_state(prefix, form, lang, opts \\ []) do
    case active_for_print(prefix, form, lang) do
      :none ->
        :none

      {:ok, row} ->
        case FormTemplate.check(form, row.content, Keyword.take(opts, [:scanner, :catalog])) do
          {:ok, _result} ->
            :usable

          {:error, refusals} ->
            if scan_unavailable?(Enum.map(refusals, & &1.code)), do: :unknown, else: :outdated
        end
    end
  end

  defp scan_unavailable?(codes), do: Enum.all?(codes, &(&1 == :scan_unavailable))

  # At most one row per template per UTC day. The pair lock serialises the look and the write; an
  # audit failure raises (or fails the match), so the print is a 500.
  defp audit_fallback(prefix, %{id: id}, codes, opts) do
    case validate_actor(Keyword.get(opts, :actor_id)) do
      {:ok, actor_id} ->
        now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)

        {:ok, _} =
          Repo.transaction(fn ->
            row = Repo.get!(OfficialFormTemplate, id, prefix: prefix)
            lock_pair(prefix, row.form_id, row.locale)

            unless fallback_audited_on?(prefix, id, DateTime.to_date(now)) do
              write_event(:fallback, prefix, row, actor_id, %{
                codes: Enum.map(codes, &Atom.to_string/1)
              })
            end
          end)

        :ok

      {:error, _} ->
        Logger.warning("official form template fallback not audited: no actor template_id=#{id}")
    end
  end

  # One row, the latest fallback of this template (audit index on resource type, id and time).
  defp fallback_audited_on?(prefix, id, day) do
    case Audit.latest_matching(prefix, "official_form_template", id, [action(:fallback)]) do
      nil -> false
      entry -> Date.compare(DateTime.to_date(entry.timestamp), day) != :lt
    end
  end

  defp log_refused(form, row, codes) do
    Logger.warning(
      "official form template refused at print: form=#{form} locale=#{row.locale} " <>
        "version=#{row.version_no} template_id=#{row.id} codes=#{codes}"
    )
  end

  @doc """
  Metadata of the templates (every column except `:content`), newest version first per pair.
  `filters`: optional `:form`, `:locale` (equality; ignored when not strings). Rows per tenant are
  bounded by administrator uploads (forms x 3 locales x versions), so there is no cap.
  """
  @spec list(String.t(), map() | keyword()) :: {:ok, [map()]} | {:error, :invalid_schema_name}
  def list(prefix, filters \\ %{}) when is_binary(prefix) do
    with {:ok, _tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      fields = OfficialFormTemplate.metadata_fields()

      query =
        from(t in OfficialFormTemplate,
          order_by: [asc: t.form_id, asc: t.locale, desc: t.version_no],
          select: map(t, ^fields)
        )

      query =
        Enum.reduce([form: :form_id, locale: :locale], query, fn {key, column}, q ->
          case Access.get(filters, key) do
            value when is_binary(value) -> where(q, [t], field(t, ^column) == ^value)
            _ -> q
          end
        end)

      {:ok, Repo.all(query, prefix: prefix)}
    end
  end

  @doc """
  The names a company may insert into its copy of a form (the field picker): compiled platform
  data from `FormTemplate.Fields.catalog/1`, tenant-free.
  """
  defdelegate field_catalog(form), to: FormTemplate.Fields, as: :catalog

  @doc "The fixed 409 text of a context-level conflict reason."
  @spec conflict_reason(:not_a_draft | :not_retirable | :not_rollbackable) :: String.t()
  def conflict_reason(:not_a_draft), do: "template is not a draft"
  def conflict_reason(:not_retirable), do: "template is already retired"

  def conflict_reason(:not_rollbackable),
    do: "only a retired template that was once active can be rolled back to"

  # -- transitions --------------------------------------------------------------------------

  defp do_activate(prefix, id, code, actor_id, opts) do
    case lock_row(prefix, id) do
      nil ->
        {:error, :not_found}

      %OfficialFormTemplate{status: status} when status != "draft" ->
        {:error, {:conflict, :not_a_draft}}

      %OfficialFormTemplate{} = row ->
        lock_pair(prefix, row.form_id, row.locale)

        with {:ok, _result} <- check(row.form_id, row.content, opts) do
          now = DateTime.utc_now()
          superseded_id = supersede(prefix, row.form_id, row.locale, now)

          from(t in OfficialFormTemplate, where: t.id == ^id)
          |> Repo.update_all(
            [
              set: [
                status: "active",
                activated_by: actor_id,
                activated_at: now,
                reason_code: code,
                updated_at: now
              ]
            ],
            prefix: prefix
          )

          updated = Repo.get!(OfficialFormTemplate, id, prefix: prefix)

          write_event(:activated, prefix, updated, actor_id, %{
            superseded_id: superseded_id,
            self_activated: actor_id == row.created_by
          })

          {:ok, updated}
        end
    end
  end

  defp do_retire(prefix, id, code, actor_id) do
    case lock_row(prefix, id) do
      nil ->
        {:error, :not_found}

      %OfficialFormTemplate{status: "retired"} ->
        {:error, {:conflict, :not_retirable}}

      %OfficialFormTemplate{} ->
        now = DateTime.utc_now()

        from(t in OfficialFormTemplate, where: t.id == ^id)
        |> Repo.update_all(
          [set: [status: "retired", retired_at: now, reason_code: code, updated_at: now]],
          prefix: prefix
        )

        updated = Repo.get!(OfficialFormTemplate, id, prefix: prefix)
        write_event(:retired, prefix, updated, actor_id, %{})
        {:ok, updated}
    end
  end

  defp do_rollback(prefix, id, code, actor_id, opts) do
    case lock_row(prefix, id) do
      nil ->
        {:error, :not_found}

      %OfficialFormTemplate{status: status, activated_at: activated_at}
      when status != "retired" or is_nil(activated_at) ->
        {:error, {:conflict, :not_rollbackable}}

      %OfficialFormTemplate{} = source ->
        lock_pair(prefix, source.form_id, source.locale)

        with {:ok, _result} <- check(source.form_id, source.content, opts) do
          now = DateTime.utc_now()
          superseded_id = supersede(prefix, source.form_id, source.locale, now)

          row =
            Repo.insert!(
              %OfficialFormTemplate{
                id: Ecto.UUID.generate(),
                standard_version: source.standard_version,
                tenant_id: source.tenant_id,
                form_id: source.form_id,
                locale: source.locale,
                version_no: next_version(prefix, source.form_id, source.locale),
                status: "active",
                content: source.content,
                byte_size: source.byte_size,
                sha256: source.sha256,
                summary: source.summary,
                rollback_of: source.id,
                created_by: actor_id,
                activated_by: actor_id,
                activated_at: now,
                reason_code: code,
                inserted_at: now,
                updated_at: now
              },
              prefix: prefix
            )

          write_event(:rolled_back, prefix, row, actor_id, %{
            superseded_id: superseded_id,
            self_activated: actor_id == source.created_by
          })

          {:ok, row}
        end
    end
  end

  # Retires the current active row of the pair first, so the partial unique index never sees two.
  # Conditional on `status = 'active'`: a concurrent `retire/4` that got there first is not undone.
  defp supersede(prefix, form, locale, now) do
    {_n, rows} =
      from(t in OfficialFormTemplate,
        where: t.form_id == ^form and t.locale == ^locale and t.status == "active",
        select: t.id
      )
      |> Repo.update_all(
        [
          set: [
            status: "retired",
            retired_at: now,
            reason_code: "superseded",
            updated_at: now
          ]
        ],
        prefix: prefix
      )

    List.first(rows)
  end

  defp lock_row(prefix, id) do
    from(t in OfficialFormTemplate, where: t.id == ^id, lock: "FOR UPDATE")
    |> Repo.one(prefix: prefix)
  end

  # Advisory locks are database-wide, so the schema name is part of the key.
  defp lock_pair(prefix, form, locale) do
    Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
      prefix <> ":" <> form <> ":" <> locale
    ])
  end

  defp resolve_standard(_prefix, _form, _locale, {:explicit, value}), do: value

  defp resolve_standard(prefix, form, locale, :inherit) do
    from(t in OfficialFormTemplate,
      where: t.form_id == ^form and t.locale == ^locale,
      order_by: [desc: t.version_no],
      limit: 1,
      select: t.standard_version
    )
    |> Repo.one(prefix: prefix)
    |> case do
      nil -> standard_string(form)
      value -> value
    end
  end

  defp next_version(prefix, form, locale) do
    from(t in OfficialFormTemplate,
      where: t.form_id == ^form and t.locale == ^locale,
      select: coalesce(max(t.version_no), 0) + 1
    )
    |> Repo.one!(prefix: prefix)
  end

  defp check(form, bytes, opts) do
    case FormTemplate.check(form, bytes, opts) do
      {:ok, result} -> {:ok, result}
      {:error, refusals} -> {:error, {:refused, refusals}}
    end
  end

  # -- audit --------------------------------------------------------------------------------

  defp write_event(kind, prefix, %OfficialFormTemplate{} = row, actor_id, extra) do
    entry = %{
      actor_id: actor_id,
      action: action(kind),
      resource_type: "official_form_template",
      resource_id: row.id,
      before_state: nil,
      after_state:
        with_codes(
          %{
            "template_id" => row.id,
            "form" => row.form_id,
            "locale" => row.locale,
            "version_no" => row.version_no,
            "sha256" => row.sha256,
            "actor_id" => actor_id,
            "reason_code" => row.reason_code,
            "rollback_of" => row.rollback_of,
            "superseded_id" => Map.get(extra, :superseded_id),
            "self_activated" => Map.get(extra, :self_activated)
          },
          extra
        )
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _entry} -> :ok
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  # Only the fallback carries the refusal codes; the other actions keep their key set.
  defp with_codes(state, %{codes: codes}), do: Map.put(state, "codes", codes)
  defp with_codes(state, _extra), do: state

  defp action(:uploaded), do: "document.official_form_template_uploaded"
  defp action(:activated), do: "document.official_form_template_activated"
  defp action(:retired), do: "document.official_form_template_retired"
  defp action(:rolled_back), do: "document.official_form_template_rolled_back"
  defp action(:fallback), do: "document.official_form_template_fallback"

  # -- input --------------------------------------------------------------------------------

  defp validate_form(form) when is_binary(form) do
    if form in FormPrint.forms(), do: :ok, else: {:error, {:unprocessable, :unknown_form}}
  end

  defp validate_form(_), do: {:error, {:unprocessable, :unknown_form}}

  defp validate_locale(locale) when locale in @locales, do: :ok
  defp validate_locale(_), do: {:error, {:unprocessable, :invalid_locale}}

  defp validate_bytes(bytes) when is_binary(bytes), do: :ok
  defp validate_bytes(_), do: {:error, {:unprocessable, :invalid_bytes}}

  defp validate_reason(attrs) when is_map(attrs) do
    code = Map.get(attrs, :reason_code)

    if is_binary(code) and Regex.match?(@reason_code_re, code),
      do: {:ok, code},
      else: {:error, {:unprocessable, :invalid_reason_code}}
  end

  defp validate_reason(_), do: {:error, {:unprocessable, :invalid_reason_code}}

  defp validate_actor(actor) when is_binary(actor) do
    case Ecto.UUID.cast(actor) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, {:unprocessable, :invalid_actor}}
    end
  end

  defp validate_actor(_), do: {:error, {:unprocessable, :invalid_actor}}

  defp cast_id(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :not_found}
    end
  end

  defp cast_id(_), do: {:error, :not_found}
end
