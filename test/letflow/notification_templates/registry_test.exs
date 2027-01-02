defmodule Letflow.NotificationTemplates.RegistryTest do
  @moduledoc """
  REQ-563 / GH #3199: R1 the registry key set and allow-list, N1 no secret-looking name.
  REQ-815 / GH #4340: R4..R7 the six registered mail templates in the three languages of the
  platform, the language part of the locale and the moduledoc that states the rule.
  L-06 S4 (item audit `docs/status/item-audit-L-06.md`, slice S4): S4a..S4g the two keys that
  shipped no texts of their own (`problem_report_status`, `tenant_registered`) carry their own
  Russian and Kazakh texts, and the fallback of the registry is left as it is.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.NotificationTemplates
  alias Letflow.NotificationTemplates.Registry

  @deny ~w(password token secret key api credential session sec)

  # REQ-815: the six registered mail templates that ship their own ru and kk texts.
  @translated ~w(task_assigned exam_assigned asset_expiry_reminder exam_reminder password_reset_hint exam_result)

  # The keys that shipped their own texts before REQ-815 (T-3027, T-4606).
  @translated_before ~w(problem_report_handled stock_conclusion_expiry)

  # L-06 S4: the two keys that shipped NO texts of their own until this slice.
  @translated_l06 ~w(problem_report_status tenant_registered)

  defp placeholders_in(text) do
    ~r/\{([a-z_]+)\}/
    |> Regex.scan(text)
    |> Enum.map(fn [_whole, name] -> name end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  # The placeholder names of a text in the ORDER they appear in it: the Russian and the
  # Kazakh text of a key carry the placeholders of the English text in the same order.
  defp placeholders_in_order(text) do
    ~r/\{([a-z_]+)\}/
    |> Regex.scan(text)
    |> Enum.map(fn [_whole, name] -> name end)
  end

  test "RG1 the ten keys have the exact allow-lists" do
    assert Registry.keys() ==
             ~w(asset_expiry_reminder exam_assigned exam_reminder exam_result password_reset_hint problem_report_handled problem_report_status stock_conclusion_expiry task_assigned tenant_registered)

    for key <- ~w(exam_assigned exam_reminder),
        do:
          assert(Registry.placeholders(key) == ~w(exam_title candidate_name deadline tenant_name))

    assert Registry.placeholders("exam_result") ==
             ~w(exam_title candidate_name result_status score_percent tenant_name)

    assert Registry.placeholders("task_assigned") ==
             ~w(task_name process_name assignee_name due_date tenant_name)

    assert Registry.placeholders("asset_expiry_reminder") ==
             ~w(asset_name asset_code expiry_date responsible_name tenant_name)

    assert Registry.placeholders("password_reset_hint") == ~w(user_name tenant_name)

    assert Registry.placeholders("problem_report_status") ==
             ~w(user_name report_number status_text reply_text tenant_name)

    # T-2592 (pilot gap G4): the template of the notification step.
    assert Registry.placeholders("tenant_registered") ==
             ~w(tenant_name tenant_slug registered_by)

    # T-3027 (BP-PLATFORM-12 G2): the receipt of the platform owner that the report was
    # handled. The placeholders are display values only: the number and the status.
    assert Registry.placeholders("problem_report_handled") == ~w(report_number report_status)

    # T-4606 (BP-STOCK-58, slice S9 of `docs/bp/stock/conclusions.md` section 6): the warning
    # before a customs conclusion ends. The placeholders are display values of the conclusion.
    assert Registry.placeholders("stock_conclusion_expiry") ==
             ~w(conclusion_name conclusion_kind tnved_code expiry_date tenant_name)

    assert Registry.fetch("other") == :error
    assert Registry.placeholders("other") == []
  end

  test "N1 no placeholder of any key looks like a credential and none matches sec://" do
    for key <- Registry.keys(), name <- Registry.placeholders(key) do
      refute Enum.any?(@deny, &String.contains?(name, &1)), name
      refute name =~ "sec://"
    end
  end

  test "the defaults pass the same validation as a PUT" do
    for key <- Registry.keys() do
      assert {:ok, _} =
               NotificationTemplates.validate_subject(key, Registry.default(key, :subject))

      assert {:ok, _} = NotificationTemplates.validate_body(key, Registry.default(key, :body))
    end
  end

  test "RG2 a key that ships translations answers the text of the locale it is given" do
    # T-3027: the platform's own wording of a key it ships, in the locale of the recipient.
    for locale <- ~w(en ru kk) do
      assert {:ok, _} =
               NotificationTemplates.validate_subject(
                 "problem_report_handled",
                 Registry.default("problem_report_handled", :subject, locale)
               )

      assert {:ok, _} =
               NotificationTemplates.validate_body(
                 "problem_report_handled",
                 Registry.default("problem_report_handled", :body, locale)
               )
    end

    # the Russian and the Kazakh text are the platform's own, not the English one
    refute Registry.default("problem_report_handled", :subject, "ru") ==
             Registry.default("problem_report_handled", :subject)

    refute Registry.default("problem_report_handled", :body, "kk") ==
             Registry.default("problem_report_handled", :body)

    # a locale the key does not translate falls back to the default
    assert Registry.default("problem_report_handled", :subject, "de") ==
             Registry.default("problem_report_handled", :subject)

    # the fallback of the registry: a LOCALE the key does not translate answers the English
    # text. Since L-06 S4 every registered key carries its own ru and kk texts, so the
    # fallback is the one of the locale, not the one of a key without translations.
    for locale <- ["de", "uz", "en-GB", nil] do
      assert Registry.default("tenant_registered", :subject, locale) ==
               Registry.default("tenant_registered", :subject)
    end
  end

  test "RG3 the stock conclusion warning ships its own ru and kk texts" do
    # T-4606 (BP-STOCK-58, slice S9 of `docs/bp/stock/conclusions.md` section 6): the key ships the
    # three languages of the platform; the LOCALE OF THE COMPANY'S MAIL (the tenant's
    # `default_locale`, the locale `Letflow.Notifications` renders in) picks the text.
    for locale <- ~w(ru kk) do
      refute Registry.default("stock_conclusion_expiry", :subject, locale) ==
               Registry.default("stock_conclusion_expiry", :subject)

      refute Registry.default("stock_conclusion_expiry", :body, locale) ==
               Registry.default("stock_conclusion_expiry", :body)
    end

    # a locale the key does not translate falls back to the default
    assert Registry.default("stock_conclusion_expiry", :subject, "de") ==
             Registry.default("stock_conclusion_expiry", :subject)

    for locale <- ~w(en ru kk) do
      assert {:ok, _} =
               NotificationTemplates.validate_subject(
                 "stock_conclusion_expiry",
                 Registry.default("stock_conclusion_expiry", :subject, locale)
               )

      assert {:ok, _} =
               NotificationTemplates.validate_body(
                 "stock_conclusion_expiry",
                 Registry.default("stock_conclusion_expiry", :body, locale)
               )
    end
  end

  describe "REQ-815 the six registered mail templates in three languages" do
    test "R4 every key that ships the three languages answers a ru and a kk text of its own" do
      for key <- @translated, field <- [:subject, :body] do
        en = Registry.default(key, field, "en")
        ru = Registry.default(key, field, "ru")
        kk = Registry.default(key, field, "kk")

        for text <- [en, ru, kk] do
          assert text != "", "#{key} #{field}"

          checked =
            if field == :subject,
              do: NotificationTemplates.validate_subject(key, text),
              else: NotificationTemplates.validate_body(key, text)

          assert {:ok, _} = checked, "#{key} #{field}"
        end

        refute ru == en, "#{key} #{field}"
        refute kk == en, "#{key} #{field}"
        refute kk == ru, "#{key} #{field}"
      end
    end

    test "R5 the ru and the kk text carry exactly the placeholders of the English text" do
      for key <- @translated, field <- [:subject, :body] do
        en = placeholders_in(Registry.default(key, field, "en"))
        ru = placeholders_in(Registry.default(key, field, "ru"))
        kk = placeholders_in(Registry.default(key, field, "kk"))

        assert ru == en, "#{key} #{field}"
        assert kk == en, "#{key} #{field}"

        for name <- en do
          assert name in Registry.placeholders(key), "#{key} #{field} #{name}"
        end
      end
    end

    test "R6 the part of the locale before the first - selects the text" do
      for key <- Registry.keys(), field <- [:subject, :body] do
        # a language the key does not translate answers the English text
        for locale <- ["de", "uz", "en-GB", nil] do
          assert Registry.default(key, field, locale) == Registry.default(key, field, "en"),
                 "#{key} #{field} #{inspect(locale)}"
        end

        # the two-arity call is the English text
        assert Registry.default(key, field) == Registry.default(key, field, "en")
      end

      # a key that ships a ru and a kk text answers it for the language of the locale
      for key <- @translated ++ @translated_before ++ @translated_l06,
          field <- [:subject, :body] do
        assert Registry.default(key, field, "ru-KZ") == Registry.default(key, field, "ru")
        assert Registry.default(key, field, "kk-KZ") == Registry.default(key, field, "kk")
      end

      # the rule on the TEXT, not on the call that produces it: on origin/main the six keys
      # carry no translation, so every locale answers the English subject and these
      # assertions are red without the change.
      assert Registry.default("task_assigned", :subject, "ru") == "Задача назначена: {task_name}"

      assert Registry.default("task_assigned", :subject, "kk") ==
               "Тапсырма тағайындалды: {task_name}"

      assert Registry.default("task_assigned", :subject, "ru-KZ") ==
               "Задача назначена: {task_name}"

      assert Registry.default("task_assigned", :subject, "kk-KZ") ==
               "Тапсырма тағайындалды: {task_name}"

      for locale <- ["de", "uz", "en-GB", nil] do
        assert Registry.default("task_assigned", :subject, locale) == "Task assigned: {task_name}",
               inspect(locale)
      end
    end

    test "R7 the moduledoc states the languages, the rule and the reader check" do
      {:docs_v1, _, :elixir, _, %{"en" => moduledoc}, _, _} =
        Code.fetch_docs(Letflow.NotificationTemplates.Registry)

      refute moduledoc =~ "locale-independent"

      assert moduledoc =~ ~r/part of the locale before the first "-"/

      assert moduledoc =~ ~r/"ru", "kk"\s+and "en"/

      assert moduledoc =~ "MACHINE DRAFT"
      assert moduledoc =~ "reader"
    end
  end

  describe "L-06 S4 the two keys that shipped no texts of their own" do
    test "S4a problem_report_status answers its own ru and kk texts" do
      assert Registry.default("problem_report_status", :subject, "ru") ==
               "Ваше обращение {report_number}: {status_text}"

      assert Registry.default("problem_report_status", :body, "ru") ==
               "Здравствуйте, {user_name}! Ваше обращение {report_number} изменилось: " <>
                 "{status_text}. {reply_text} {tenant_name}"

      assert Registry.default("problem_report_status", :subject, "kk") ==
               "Сіздің өтінішіңіз {report_number}: {status_text}"

      assert Registry.default("problem_report_status", :body, "kk") ==
               "Сәлемсіз, {user_name}! Сіздің өтінішіңіз {report_number} өзгерді: " <>
                 "{status_text}. {reply_text} {tenant_name}"
    end

    test "S4b tenant_registered answers its own ru and kk texts" do
      assert Registry.default("tenant_registered", :subject, "ru") ==
               "Компания {tenant_slug} зарегистрирована"

      assert Registry.default("tenant_registered", :body, "ru") ==
               "Здравствуйте, {registered_by}! Компания {tenant_name} ({tenant_slug}) " <>
                 "зарегистрирована."

      assert Registry.default("tenant_registered", :subject, "kk") ==
               "Компания {tenant_slug} тіркелді"

      assert Registry.default("tenant_registered", :body, "kk") ==
               "Сәлемсіз, {registered_by}! Компания {tenant_name} ({tenant_slug}) тіркелді."
    end

    test "S4c neither of the two answers the English text in a ru or a kk locale" do
      for key <- @translated_l06, field <- [:subject, :body] do
        refute Registry.default(key, field, "ru") == Registry.default(key, field),
               "#{key} #{field}"

        refute Registry.default(key, field, "kk") == Registry.default(key, field),
               "#{key} #{field}"

        refute Registry.default(key, field, "ru") == Registry.default(key, field, "kk"),
               "#{key} #{field}"
      end
    end

    test "S4d a locale outside ru, kk and en answers the English text" do
      for key <- @translated_l06,
          field <- [:subject, :body],
          locale <- ["de", "uz", "en-GB", nil] do
        assert Registry.default(key, field, locale) == Registry.default(key, field, "en"),
               "#{key} #{field} #{inspect(locale)}"
      end
    end

    test "S4e the ru and the kk text carry the placeholders of the English text in the same order" do
      for key <- @translated_l06, field <- [:subject, :body] do
        en = placeholders_in_order(Registry.default(key, field, "en"))
        ru = placeholders_in_order(Registry.default(key, field, "ru"))
        kk = placeholders_in_order(Registry.default(key, field, "kk"))

        assert ru == en, "#{key} #{field}"
        assert kk == en, "#{key} #{field}"

        for name <- en do
          assert name in Registry.placeholders(key), "#{key} #{field} #{name}"
        end
      end
    end

    test "S4f the allow-list of the two entries does not change" do
      assert Registry.placeholders("problem_report_status") ==
               ~w(user_name report_number status_text reply_text tenant_name)

      assert Registry.placeholders("tenant_registered") ==
               ~w(tenant_name tenant_slug registered_by)
    end

    test "S4g the texts of the two keys pass the validation a tenant's own text passes" do
      for key <- @translated_l06, locale <- ~w(en ru kk), field <- [:subject, :body] do
        text = Registry.default(key, field, locale)

        checked =
          if field == :subject,
            do: NotificationTemplates.validate_subject(key, text),
            else: NotificationTemplates.validate_body(key, text)

        assert {:ok, _} = checked, "#{key} #{field} #{locale}"
      end
    end
  end
end
