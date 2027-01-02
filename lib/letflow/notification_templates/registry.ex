defmodule Letflow.NotificationTemplates.Registry do
  @moduledoc """
  The code registry of notification template keys (REQ-563, GH #3199). A tenant may store a
  template only for a key listed here; each key carries its placeholder allow-list and its
  platform default text.

  The allow-list names non-secret display values only. No placeholder stands for a secret, a
  token, a credential or a `sec://` reference (INV-4); a test pins that no name looks like one.

  ## The default texts of a key, in three languages (REQ-815, GH #4340)

  A key carries its own default texts in the three languages the platform ships: "ru", "kk"
  and "en". The English text is the entry's own `subject` and `body`; the Russian and the
  Kazakh text live in the entry's `translations` map -- the shape the keys
  `problem_report_handled` (T-3027) and `stock_conclusion_expiry` (T-4606) already use. A key
  that declares no `translations` answers its own English text in every locale.

  The locale selects the text (`default/3`): the EXACT locale of the translation map comes
  first, then the part of the locale before the first "-" ("ru-KZ" gives "ru", "kk-KZ" gives
  "kk"). A language the key does not translate -- "de", "uz", "en-GB", or no locale at all --
  answers the English text.

  A stored row of the tenant wins over every default (`Letflow.NotificationTemplates.preview/6`
  reads it first), and it is the stored row of EXACTLY the requested locale: a stored "ru" row
  is not used for a "ru-KZ" recipient (the REQ-563 rule).

  The wording of the Russian and the Kazakh text is a MACHINE DRAFT: a native reader checks it
  before UAT. That check is an operator step after the build, not a criterion of the change.
  The translation is the platform's own wording of a key it ships, not a tenant's: a tenant
  that wants its own wording stores a row (`Letflow.NotificationTemplates.put/7`), and that
  row wins over the translation.
  """

  @entries %{
    # L-06 S4 (item audit `docs/status/item-audit-L-06.md`, slice S4): the key ships its own
    # ru and kk texts, like the eight keys that already carried them. The wording of the two
    # languages is a MACHINE DRAFT: a native reader checks it before UAT (that check is an
    # operator step after the build, the way the moduledoc of this registry says it). The
    # placeholders of the Russian and the Kazakh text are the ones of the English text, in the
    # same order and under the same names, so the allow-list of the entry does not change.
    "problem_report_status" => %{
      placeholders: ~w(user_name report_number status_text reply_text tenant_name),
      translations: %{
        "ru" => %{
          subject: "Ваше обращение {report_number}: {status_text}",
          body:
            "Здравствуйте, {user_name}! Ваше обращение {report_number} изменилось: {status_text}. " <>
              "{reply_text} {tenant_name}"
        },
        "kk" => %{
          subject: "Сіздің өтінішіңіз {report_number}: {status_text}",
          body:
            "Сәлемсіз, {user_name}! Сіздің өтінішіңіз {report_number} өзгерді: {status_text}. " <>
              "{reply_text} {tenant_name}"
        }
      },
      subject: "Your problem report {report_number}: {status_text}",
      body:
        "Hello {user_name}, your problem report {report_number} is now: {status_text}. {reply_text} {tenant_name}"
    },
    # REQ-815 (GH #4340): the six registered mail templates carry their own default texts in
    # the three languages of the platform. The English text is the entry's own `subject` and
    # `body`; the Russian and the Kazakh text live in the entry's `translations` map -- the
    # shape the keys `problem_report_handled` (T-3027) and `stock_conclusion_expiry` (T-4606)
    # already use. The Russian and the Kazakh wording is a MACHINE DRAFT: a native reader
    # checks it before UAT (that check is an operator step after the build).
    "task_assigned" => %{
      placeholders: ~w(task_name process_name assignee_name due_date tenant_name),
      translations: %{
        "ru" => %{
          subject: "Задача назначена: {task_name}",
          body:
            "Здравствуйте, {assignee_name}! Вам назначена задача {task_name} по процессу " <>
              "{process_name}. Срок: {due_date}. {tenant_name}"
        },
        "kk" => %{
          subject: "Тапсырма тағайындалды: {task_name}",
          body:
            "Сәлемсіз, {assignee_name}! Сізге {process_name} процесі бойынша {task_name} " <>
              "тапсырмасы тағайындалды. Мерзім: {due_date}. {tenant_name}"
        }
      },
      subject: "Task assigned: {task_name}",
      body:
        "Hello {assignee_name}, the task {task_name} of the process {process_name} " <>
          "is assigned to you. Due: {due_date}. {tenant_name}"
    },
    "exam_assigned" => %{
      placeholders: ~w(exam_title candidate_name deadline tenant_name),
      translations: %{
        "ru" => %{
          subject: "Экзамен назначен: {exam_title}",
          body:
            "Здравствуйте, {candidate_name}! Вам назначен экзамен {exam_title}. " <>
              "Срок сдачи: {deadline}. {tenant_name}"
        },
        "kk" => %{
          subject: "Емтихан тағайындалды: {exam_title}",
          body:
            "Сәлемсіз, {candidate_name}! Сізге {exam_title} емтиханы тағайындалды. " <>
              "Тапсыру мерзімі: {deadline}. {tenant_name}"
        }
      },
      subject: "Exam assigned: {exam_title}",
      body:
        "Hello {candidate_name}, the exam {exam_title} is assigned to you. " <>
          "Deadline: {deadline}. {tenant_name}"
    },
    "asset_expiry_reminder" => %{
      placeholders: ~w(asset_name asset_code expiry_date responsible_name tenant_name),
      translations: %{
        "ru" => %{
          subject: "Напоминание об окончании срока актива: {asset_name}",
          body:
            "Здравствуйте, {responsible_name}! Срок действия актива {asset_name} " <>
              "({asset_code}) истекает {expiry_date}. {tenant_name}"
        },
        "kk" => %{
          subject: "Активтің мерзімі аяқталуы туралы ескерту: {asset_name}",
          body:
            "Сәлемсіз, {responsible_name}! {asset_name} активі ({asset_code}) қолданылу " <>
              "мерзімі {expiry_date} күні аяқталады. {tenant_name}"
        }
      },
      subject: "Asset expiry reminder: {asset_name}",
      body:
        "Hello {responsible_name}, the validity of the asset {asset_name} ({asset_code}) " <>
          "ends on {expiry_date}. {tenant_name}"
    },
    "exam_reminder" => %{
      placeholders: ~w(exam_title candidate_name deadline tenant_name),
      translations: %{
        "ru" => %{
          subject: "Напоминание об экзамене: {exam_title}",
          body:
            "Здравствуйте, {candidate_name}! Напоминаем, что подходит срок сдачи экзамена " <>
              "{exam_title}. Срок сдачи: {deadline}. {tenant_name}"
        },
        "kk" => %{
          subject: "Емтихан ескертуі: {exam_title}",
          body:
            "Сәлемсіз, {candidate_name}! {exam_title} емтиханы тапсыру мерзімі жақындады. " <>
              "Тапсыру мерзімі: {deadline}. {tenant_name}"
        }
      },
      subject: "Exam reminder: {exam_title}",
      body:
        "Hello {candidate_name}, a reminder that the exam {exam_title} is due. " <>
          "Deadline: {deadline}. {tenant_name}"
    },
    "password_reset_hint" => %{
      placeholders: ~w(user_name tenant_name),
      translations: %{
        "ru" => %{
          subject: "Установите новый пароль",
          body:
            "Здравствуйте, {user_name}! Администратор {tenant_name} просит вас установить " <>
              "новый пароль. На странице входа в вашу рабочую область выберите " <>
              "«Забыли пароль» и следуйте указаниям в полученном письме. Если вы не ожидали " <>
              "это сообщение, свяжитесь с администратором."
        },
        "kk" => %{
          subject: "Жаңа пароль орнатыңыз",
          body:
            "Сәлемсіз, {user_name}! {tenant_name} әкімшісі сізге жаңа пароль орнатуды " <>
              "сұрайды. Жұмыс орныңыздың кіру бетінде «Құпиясөзді ұмыттым» деп " <>
              "таңдап, кейін келетін хабардың нұсқауларын орындаңыз. Бұл хабарды күтпеген " <>
              "болсаңыз, әкімшіңізге хабарласыңыз."
        }
      },
      subject: "Set a new password",
      body:
        "Hello {user_name}, an administrator of {tenant_name} asks you to set a new password. " <>
          "On the sign-in page of your workspace choose \"Forgot password\" and follow the " <>
          "e-mail you then receive. If you did not expect this message, contact your administrator."
    },
    "exam_result" => %{
      placeholders: ~w(exam_title candidate_name result_status score_percent tenant_name),
      translations: %{
        "ru" => %{
          subject: "Результат экзамена: {exam_title}",
          body:
            "Здравствуйте, {candidate_name}! Ваш результат за экзамен {exam_title}: " <>
              "{result_status}, балл {score_percent}%. {tenant_name}"
        },
        "kk" => %{
          subject: "Емтихан нәтижесі: {exam_title}",
          body:
            "Сәлемсіз, {candidate_name}! {exam_title} емтиханы бойынша нәтижеңіз: " <>
              "{result_status}, ұпай {score_percent}%. {tenant_name}"
        }
      },
      subject: "Exam result: {exam_title}",
      body:
        "Hello {candidate_name}, your result for the exam {exam_title}: {result_status}, " <>
          "score {score_percent}%. {tenant_name}"
    },
    # T-2592 (pilot gap G4, the "Register a tenant" pilot): the template of the
    # NOTIFICATION STEP. The step sends this key to an address read from a variable;
    # the placeholders are display values only (no secret, no token, no credential).
    # L-06 S4 (item audit `docs/status/item-audit-L-06.md`, slice S4): the key ships its own
    # ru and kk texts as well. The tenant is the COMPANY of the platform (the word the
    # product's own catalogues use), the wording of the two languages is a MACHINE DRAFT and a
    # native reader checks it before UAT (an operator step after the build). The placeholders
    # of the Russian and the Kazakh text are the ones of the English text, in the same order
    # and under the same names.
    "tenant_registered" => %{
      placeholders: ~w(tenant_name tenant_slug registered_by),
      translations: %{
        "ru" => %{
          subject: "Компания {tenant_slug} зарегистрирована",
          body:
            "Здравствуйте, {registered_by}! Компания {tenant_name} ({tenant_slug}) " <>
              "зарегистрирована."
        },
        "kk" => %{
          subject: "Компания {tenant_slug} тіркелді",
          body: "Сәлемсіз, {registered_by}! Компания {tenant_name} ({tenant_slug}) тіркелді."
        }
      },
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

  The EXACT locale of the key's translations comes first, then the part of the locale before
  the first "-": "ru-KZ" answers the "ru" text, "kk-KZ" the "kk" text. A language the key does
  not translate ("de", "uz", "en-GB", no locale at all) answers the key's own default (English).

  The locale selects a STORED row first
  (`Letflow.NotificationTemplates.preview/6` reads it before this function), so this is
  what the platform says when the tenant stored nothing.
  """
  @spec default(String.t(), :subject | :body, String.t() | nil) :: String.t()
  def default(key, field, locale) when field in [:subject, :body] do
    entry = Map.fetch!(@entries, key)
    translations = Map.get(entry, :translations, %{})

    case translation(translations, locale, field) do
      nil -> Map.fetch!(entry, field)
      text -> text
    end
  end

  # The exact locale of the translation map, then the language part of the locale.
  defp translation(translations, locale, field) when is_binary(locale) do
    case Map.get(translations, locale) do
      %{^field => text} -> text
      _other -> language_part(translations, locale, field)
    end
  end

  defp translation(_translations, _locale, _field), do: nil

  defp language_part(translations, locale, field) do
    locale
    |> String.split("-")
    |> List.first()
    |> then(&Map.get(translations, &1, %{}))
    |> Map.get(field)
  end
end
