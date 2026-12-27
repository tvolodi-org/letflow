defmodule Letflow.NotificationTemplates.Registry do
  @moduledoc """
  The code registry of notification template keys (REQ-563, GH #3199). A tenant may store a
  template only for a key listed here; each key carries its placeholder allow-list and its
  platform default text.

  The allow-list names non-secret display values only. No placeholder stands for a secret, a
  token, a credential or a `sec://` reference (INV-4); a test pins that no name looks like one.
  The default of a key is a locale-independent constant: the locale selects a stored row, not a
  default. A key that ships its OWN translations is the one exception (the section below).

  ## A key that carries its own translations (T-3027)

  A key may declare `translations`: the platform's own text of that key in another locale
  (`"ru"`, `"kk"`). The locale of the RECIPIENT selects the text: the tenant's stored row
  wins, then the key's translation for that locale, then the key's own default (English).
  A key without translations behaves exactly as before -- one text for every locale.

  The translation is the platform's own wording of a key it ships, not a tenant's: a tenant
  that wants its own wording stores a row (`Letflow.NotificationTemplates.put/7`), and that
  row wins over the translation.
  """

  @entries %{
    "problem_report_status" => %{
      placeholders: ~w(user_name report_number status_text reply_text tenant_name),
      subject: "Your problem report {report_number}: {status_text}",
      body:
        "Hello {user_name}, your problem report {report_number} is now: {status_text}. {reply_text} {tenant_name}"
    },
    "task_assigned" => %{
      placeholders: ~w(task_name process_name assignee_name due_date tenant_name),
      subject: "Task assigned: {task_name}",
      body:
        "Hello {assignee_name}, the task {task_name} of the process {process_name} " <>
          "is assigned to you. Due: {due_date}. {tenant_name}"
    },
    "exam_assigned" => %{
      placeholders: ~w(exam_title candidate_name deadline tenant_name),
      subject: "Exam assigned: {exam_title}",
      body:
        "Hello {candidate_name}, the exam {exam_title} is assigned to you. " <>
          "Deadline: {deadline}. {tenant_name}"
    },
    "asset_expiry_reminder" => %{
      placeholders: ~w(asset_name asset_code expiry_date responsible_name tenant_name),
      subject: "Asset expiry reminder: {asset_name}",
      body:
        "Hello {responsible_name}, the validity of the asset {asset_name} ({asset_code}) " <>
          "ends on {expiry_date}. {tenant_name}"
    },
    "exam_reminder" => %{
      placeholders: ~w(exam_title candidate_name deadline tenant_name),
      subject: "Exam reminder: {exam_title}",
      body:
        "Hello {candidate_name}, a reminder that the exam {exam_title} is due. " <>
          "Deadline: {deadline}. {tenant_name}"
    },
    "password_reset_hint" => %{
      placeholders: ~w(user_name tenant_name),
      subject: "Set a new password",
      body:
        "Hello {user_name}, an administrator of {tenant_name} asks you to set a new password. " <>
          "On the sign-in page of your workspace choose \"Forgot password\" and follow the " <>
          "e-mail you then receive. If you did not expect this message, contact your administrator."
    },
    "exam_result" => %{
      placeholders: ~w(exam_title candidate_name result_status score_percent tenant_name),
      subject: "Exam result: {exam_title}",
      body:
        "Hello {candidate_name}, your result for the exam {exam_title}: {result_status}, " <>
          "score {score_percent}%. {tenant_name}"
    },
    # T-2592 (pilot gap G4, the "Register a tenant" pilot): the template of the
    # NOTIFICATION STEP. The step sends this key to an address read from a variable;
    # the placeholders are display values only (no secret, no token, no credential).
    "tenant_registered" => %{
      placeholders: ~w(tenant_name tenant_slug registered_by),
      subject: "Tenant {tenant_slug} is registered",
      body: "Hello {registered_by}, the tenant {tenant_name} ({tenant_slug}) is registered."
    },
    # T-3027 (BP-PLATFORM-12 G2): the receipt the platform owner gets that the problem
    # report they handled is done. The placeholders are the number and the status of the
    # report -- the customer's text never leaves the platform schema (INV-4).
    "problem_report_handled" => %{
      placeholders: ~w(report_number report_status),
      subject: "Problem report {report_number} handled",
      body: "The problem report {report_number} is now: {report_status}.",
      translations: %{
        "ru" => %{
          subject: "Обращение {report_number} обработано",
          body: "Обращение {report_number} имеет статус: {report_status}."
        },
        "kk" => %{
          subject: "{report_number} өтініші өңделді",
          body: "{report_number} өтінішінің мәртебесі: {report_status}."
        }
      }
    },
    # T-4606 (BP-STOCK-58, slice S9 of `docs/bp/stock/conclusions.md` section 6): the warning
    # the company gets before a customs conclusion (ТН ВЭД) ends. The placeholders are display
    # values of the conclusion itself; the recipients are users of the company, so no address is
    # ever a value (INV-4). The key ships its own ru and kk texts: the kind of the conclusion is
    # written in the language of the company's mail (the locale the tenant renders in).
    "stock_conclusion_expiry" => %{
      placeholders: ~w(conclusion_name conclusion_kind tnved_code expiry_date tenant_name),
      subject: "Conclusion {conclusion_name} ends on {expiry_date}",
      body:
        "The customs conclusion {conclusion_name} ({conclusion_kind}, TN VED code {tnved_code}) " <>
          "is valid until {expiry_date}. {tenant_name}",
      translations: %{
        "ru" => %{
          subject: "Заключение {conclusion_name} заканчивается {expiry_date}",
          body:
            "Заключение {conclusion_name} ({conclusion_kind}, код ТН ВЭД {tnved_code}) " <>
              "действует до {expiry_date}. {tenant_name}"
        },
        "kk" => %{
          subject: "{conclusion_name} қорытындысы {expiry_date} күні аяқталады",
          body:
            "{conclusion_name} қорытындысы ({conclusion_kind}, СЭҚ ТН коды {tnved_code}) " <>
              "{expiry_date} күніне дейін қолданылады. {tenant_name}"
        }
      }
    }
  }

  @doc "The registered template keys."
  @spec keys() :: [String.t()]
  def keys, do: @entries |> Map.keys() |> Enum.sort()

  @doc "The entry of a key, or `:error` when the key is not registered."
  @spec fetch(term()) :: {:ok, map()} | :error
  def fetch(key) when is_binary(key), do: Map.fetch(@entries, key)
  def fetch(_key), do: :error

  @doc "The placeholder allow-list of a registered key."
  @spec placeholders(String.t()) :: [String.t()]
  def placeholders(key) do
    case fetch(key) do
      {:ok, entry} -> entry.placeholders
      :error -> []
    end
  end

  @doc "The platform default `:subject` or `:body` text of a registered key."
  @spec default(String.t(), :subject | :body) :: String.t()
  def default(key, field) when field in [:subject, :body] do
    @entries |> Map.fetch!(key) |> Map.fetch!(field)
  end

  @doc """
  The platform default text of a registered key IN ONE LOCALE.

  A key that declares a translation for the locale answers that text; every other locale
  answers the key's own default. The locale selects a STORED row first
  (`Letflow.NotificationTemplates.preview/6` reads it before this function), so this is
  what the platform says when the tenant stored nothing.
  """
  @spec default(String.t(), :subject | :body, String.t() | nil) :: String.t()
  def default(key, field, locale) when field in [:subject, :body] do
    entry = Map.fetch!(@entries, key)

    case Map.get(Map.get(entry, :translations, %{}), locale) do
      %{^field => text} -> text
      _other -> Map.fetch!(entry, field)
    end
  end
end
