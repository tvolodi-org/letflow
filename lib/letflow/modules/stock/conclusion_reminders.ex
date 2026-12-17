defmodule Letflow.Modules.Stock.ConclusionReminders do
  @moduledoc """
  The expiry warning of the import and export conclusion register (BP-STOCK-58, slice S9 of
  `docs/bp/stock/conclusions.md` section 6).

  `sweep/1` is the Poller's per-tenant entry: it warns the users the company named about every
  REGISTERED conclusion whose end date lies in the window `today .. today + N` days (UTC dates,
  both ends inclusive). `N` is the company's own setting `stock.conclusion_warning_days`
  (absent = 30) and the recipients are the users of `stock.conclusion_warning_user_ids`
  (absent or empty = nobody is warned). Both come from the settings row of the tenant the prefix
  names, the same row the register reads its own days from, so the mail and the "ending" pill of
  the register cannot disagree (`Letflow.Modules.Stock.ConclusionReads`).

  **No flag** (owner, D-277): the off state is the company that named nobody -- the sweep stops
  before it reads the register, and a tenant without an active `stock` install is skipped inside
  `sweep/1` altogether.

  The window is the one the register reads: a conclusion that is not yet valid is not "ending" on
  the screen, so it is not warned about either.

  Dedupe: the `trigger_ref` is a UUID derived from the conclusion id, its end date and the
  recipient's user id, so one conclusion warns one recipient once per end date and a conclusion
  whose end date changed warns again. A delivery-log row with that `template_key` and
  `trigger_ref` (any status, so also a recipient without an e-mail) stops a second mail. The
  sweep calls the synchronous `Letflow.Notifications.deliver/7`, so the log row exists before the
  next candidate and the next tick. Two nodes sweeping one tenant at the same instant are not
  guarded (the same bound the asset expiry reminder has).

  **Only an active user is warned.** The mail carries the name of the conclusion, its TN VED code
  and the end date of the company's register, so a user the company deactivated (a leaver) has no
  business receiving it: the sweep keeps the ids of the settings list whose user of THIS tenant is
  `:active` and drops the rest. The status is read from the tenant the prefix names (INV-1), so
  a user of another company is not even seen. An id that names no user of this company is left to
  `Letflow.Notifications.deliver/7`, which logs it as `skipped/no_email` (the design's section 6: a
  recipient without an e-mail is logged and not repeated); only a user that is known and inactive
  is dropped without a log row.

  **Paging.** The due conclusions are read in pages of `@batch` and the pages are walked to the
  end, in the order of their end date and their id, so a company with more than `@batch`
  conclusions ending inside the window is warned of ALL of them in one tick (the asset expiry
  reminder stops at the first page). The walk is bounded by the Poller, which kills the sweep of
  one tenant that runs longer than `Letflow.Scheduler.sweep_task_timeout_ms/0`; a killed sweep
  keeps what it warned and the rest is warned by the next tick.

  Never raises (INV-8). The register is read by the tenant `:prefix` only (INV-1) and every value
  is bound (INV-7).
  """

  import Ecto.Query, only: [from: 2, where: 3]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity.User
  alias Letflow.Modules.Stock.ConclusionReads
  alias Letflow.Modules.TenantModule
  alias Letflow.Notifications
  alias Letflow.Notifications.Delivery
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @template "stock_conclusion_expiry"
  @type_name "stock_conclusion"
  @batch 200

  # The words of the kind of a conclusion, in the language of the company's mail. The web screen uses
  # the same words (`web/src/modules/stock/conclusions/conclusionMessages.ts`).
  @kind_words %{
    "en" => %{"import" => "import", "export" => "export"},
    "ru" => %{"import" => "ввоз", "export" => "вывоз"},
    "kk" => %{"import" => "әкелу", "export" => "әкету"}
  }

  @doc """
  The Poller's per-tenant entry: nothing for a tenant without an active `stock` install; then
  `send_reminders/2` with the current time. Never raises.
  """
  @spec sweep(String.t()) :: :ok
  def sweep(prefix) do
    if installed?(prefix), do: send_reminders(prefix, DateTime.utc_now())
    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  @doc """
  Sends the due warnings of tenant schema `prefix` as of `now` (a `DateTime`, the fake clock of
  the tests). Never raises.
  """
  @spec send_reminders(String.t(), DateTime.t()) :: :ok
  def send_reminders(prefix, %DateTime{} = now) when is_binary(prefix) do
    case plan(prefix) do
      :none ->
        :ok

      {_tenant_id, _days, []} ->
        :ok

      {tenant_id, days, recipients} ->
        today = DateTime.to_date(now)
        recipients = warned_recipients(prefix, recipients)

        if recipients == [] do
          :ok
        else
          each_due_conclusion(prefix, today, Date.add(today, days), fn conclusion ->
            warn(prefix, tenant_id, conclusion, recipients)
          end)
        end
    end

    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  # The tenant the prefix names, the window of the company and the users it named. A prefix that
  # names no tenant warns nobody.
  defp plan(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {days, recipients} <- ConclusionReads.warning_settings(prefix) do
      {tenant_id, days, recipients}
    else
      _other -> :none
    end
  end

  defp installed?(prefix) do
    match?(
      %TenantModule{},
      Repo.get_by(TenantModule, [module_id: "stock", status: :active], prefix: prefix)
    )
  end

  # The users the company named that are still ACTIVE. A user the company deactivated (a leaver)
  # is not warned any more: the mail carries the name of the conclusion, its TN VED code and the
  # end date of the company's register. The status is read from the tenant the prefix names
  # (INV-1), so a user of another company is not even seen.
  #
  # An id that names NO user of this company is kept and left to `Letflow.Notifications.deliver/7`,
  # which logs it as `skipped/no_email` (the design's section 6: a recipient without an e-mail is
  # logged and not repeated). Only a user that is known and INACTIVE is dropped, and it leaves no
  # row in the delivery log.
  defp warned_recipients(prefix, recipients) do
    statuses = recipient_statuses(prefix, recipients)

    recipients
    |> Enum.uniq()
    |> Enum.filter(fn user_id ->
      case Ecto.UUID.cast(user_id) do
        {:ok, id} -> Map.get(statuses, id) != :inactive
        _error -> true
      end
    end)
  end

  defp recipient_statuses(prefix, recipients) do
    ids =
      Enum.flat_map(recipients, fn user_id ->
        case Ecto.UUID.cast(user_id) do
          {:ok, id} -> [id]
          _error -> []
        end
      end)

    if ids == [] do
      %{}
    else
      Repo.all(from(u in User, where: u.id in ^ids, select: {u.id, u.status}), prefix: prefix)
      |> Map.new()
    end
  end

  # The due conclusions of the company, in pages of @batch, walked to the end. The cursor of a
  # page is the {end date, id} of its last row, in the order of the query.
  defp each_due_conclusion(prefix, today, edge, fun) do
    page_due_conclusions(prefix, today, edge, nil, fun)
  end

  defp page_due_conclusions(prefix, today, edge, cursor, fun) do
    rows = due_page(prefix, today, edge, cursor)
    Enum.each(rows, fun)

    if length(rows) == @batch do
      last = List.last(rows)

      page_due_conclusions(
        prefix,
        today,
        edge,
        {last.field_values["valid_to"], last.record_id},
        fun
      )
    end

    :ok
  end

  # The same borders as the "ending" filter of the register: the conclusion is registered, it has
  # started, and it ends within the window. ISO dates compare as text.
  defp due_page(prefix, today, edge, cursor) do
    low = Date.to_iso8601(today)
    high = Date.to_iso8601(edge)

    from(r in Latest,
      where:
        r.entity_type == ^@type_name and not r.deleted and
          fragment("?->>'state' = 'registered'", r.field_values) and
          fragment("?->>'valid_from' <= ?", r.field_values, ^low) and
          fragment("?->>'valid_to' >= ?", r.field_values, ^low) and
          fragment("?->>'valid_to' <= ?", r.field_values, ^high),
      order_by: [asc: fragment("?->>'valid_to'", r.field_values), asc: r.record_id],
      limit: ^@batch
    )
    |> after_cursor(cursor)
    |> Repo.all(prefix: prefix)
  end

  # The rows after the cursor in the order of the query: the end date first, the id breaks the tie.
  defp after_cursor(query, nil), do: query

  defp after_cursor(query, {valid_to, record_id}) do
    where(
      query,
      [r],
      fragment("?->>'valid_to'", r.field_values) > ^valid_to or
        (fragment("?->>'valid_to'", r.field_values) == ^valid_to and r.record_id > ^record_id)
    )
  end

  defp warn(prefix, tenant_id, %{record_id: id, field_values: fields}, recipients) do
    with {:ok, date} <- Date.from_iso8601(to_string(fields["valid_to"])) do
      date_text = Date.to_iso8601(date)
      refs = Map.new(recipients, &{&1, trigger_ref(id, date_text, &1)})
      done = reminded?(prefix, Map.values(refs))

      Enum.each(recipients, fn user_id ->
        ref = refs[user_id]

        unless MapSet.member?(done, ref) do
          Notifications.deliver(
            @template,
            user_id,
            ref,
            fn _user, _prefix, tenant -> values(fields, date, tenant) end,
            prefix,
            tenant_id
          )
        end
      end)
    end

    :ok
  end

  # The trigger references already written for one conclusion, in one query for the whole
  # recipient list. Any status counts, so also a recipient without an e-mail.
  defp reminded?(prefix, refs) do
    if refs == [] do
      MapSet.new()
    else
      Repo.all(
        from(d in Delivery,
          where: d.template_key == @template and d.trigger_ref in ^refs,
          select: d.trigger_ref
        ),
        prefix: prefix
      )
      |> MapSet.new()
    end
  end

  @doc false
  @spec trigger_ref(String.t(), String.t(), String.t()) :: String.t()
  def trigger_ref(conclusion_id, end_date, user_id) do
    <<a::48, _::4, b::12, _::2, c::62>> =
      binary_part(
        :crypto.hash(
          :sha256,
          "stock_conclusion_expiry:#{conclusion_id}:#{end_date}:#{user_id}"
        ),
        0,
        16
      )

    {:ok, uuid} = Ecto.UUID.load(<<a::48, 4::4, b::12, 2::2, c::62>>)
    uuid
  end

  @doc """
  The values of the warning mail of one conclusion: the name and the kind of the conclusion, its
  TN VED code, the day it ends and the name of the company.

  The kind is written in the language of the company's mail: the locale of the tenant's
  `default_locale`, the very locale `Letflow.Notifications` renders the template in, so the word
  and the sentence around it are of one language.
  """
  @spec values(map(), Date.t(), struct() | nil) :: map()
  def values(fields, %Date{} = end_date, tenant) do
    %{
      "conclusion_name" => Notifications.text(fields["name"]),
      "conclusion_kind" => kind_word(fields["kind"], tenant),
      "tnved_code" => Notifications.text(fields["tnved_code"]),
      "expiry_date" => Date.to_iso8601(end_date),
      "tenant_name" => Notifications.text(tenant && tenant.display_name)
    }
  end

  defp kind_word(kind, tenant) do
    locale = tenant |> Notifications.locale_of() |> String.split("-") |> hd()
    words = Map.get(@kind_words, locale, @kind_words["en"])
    Map.get(words, kind, kind)
  end
end
