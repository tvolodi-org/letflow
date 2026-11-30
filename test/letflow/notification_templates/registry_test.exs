defmodule Letflow.NotificationTemplates.RegistryTest do
  @moduledoc "REQ-563 / GH #3199: R1 the registry key set and allow-list, N1 no secret-looking name."

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.NotificationTemplates
  alias Letflow.NotificationTemplates.Registry

  @deny ~w(password token secret key api credential session sec)

  test "RG1 the nine keys have the exact allow-lists" do
    assert Registry.keys() ==
             ~w(asset_expiry_reminder exam_assigned exam_reminder exam_result password_reset_hint problem_report_handled problem_report_status task_assigned tenant_registered)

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

    # a key without translations answers the same text in every locale
    for locale <- ~w(en ru kk) do
      assert Registry.default("tenant_registered", :subject, locale) ==
               Registry.default("tenant_registered", :subject)
    end
  end
end
