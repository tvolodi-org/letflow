defmodule Letflow.Identity.TenantTest do
  use Letflow.DataCase, async: true

  alias Letflow.Identity.Tenant

  # No changeset function exists yet on `Tenant` (deferred to REQ-019, see
  # lib/letflow/design/identity-schema.md §3.1) — inserts here build the
  # struct directly and call Repo.insert/1, matching this project's existing
  # pattern for changeset-less schemas (Letflow.RowApproval.Approval).
  defp unique_slug, do: "tenant-#{Ecto.UUID.generate()}"

  test "two tenants with idp_realm_id: nil can both be inserted (partial index does not collide NULLs)" do
    assert {:ok, _} =
             Repo.insert(%Tenant{
               slug: unique_slug(),
               display_name: "Tenant A",
               idp_realm_id: nil
             })

    assert {:ok, _} =
             Repo.insert(%Tenant{
               slug: unique_slug(),
               display_name: "Tenant B",
               idp_realm_id: nil
             })
  end

  test "two tenants with the same non-null idp_realm_id: the second raises a constraint error" do
    realm_id = "realm-#{Ecto.UUID.generate()}"

    assert {:ok, _} =
             Repo.insert(%Tenant{
               slug: unique_slug(),
               display_name: "Tenant A",
               idp_realm_id: realm_id
             })

    assert_raise Ecto.ConstraintError, fn ->
      Repo.insert(%Tenant{
        slug: unique_slug(),
        display_name: "Tenant B",
        idp_realm_id: realm_id
      })
    end
  end

  test "two tenants with the same slug: the second raises a constraint error" do
    slug = unique_slug()

    assert {:ok, _} =
             Repo.insert(%Tenant{slug: slug, display_name: "Tenant A"})

    assert_raise Ecto.ConstraintError, fn ->
      Repo.insert(%Tenant{slug: slug, display_name: "Tenant B"})
    end
  end

  test "casting an invalid status value is rejected by the Ecto.Enum declaration" do
    changeset =
      Ecto.Changeset.cast(
        %Tenant{},
        %{slug: unique_slug(), display_name: "Tenant A", status: "bogus"},
        [:slug, :display_name, :status]
      )

    refute changeset.valid?
    assert %{status: _} = errors_on(changeset)
  end

  test "casting :inactive is accepted by the extended Ecto.Enum declaration (REQ-075)" do
    changeset =
      Ecto.Changeset.cast(
        %Tenant{},
        %{slug: unique_slug(), display_name: "Tenant A", status: "inactive"},
        [:slug, :display_name, :status]
      )

    assert changeset.valid?
    assert Ecto.Changeset.get_change(changeset, :status) == :inactive
  end

  describe "admin_patch_changeset/2 (REQ-075)" do
    test "casts display_name but structurally cannot write status" do
      tenant = %Tenant{slug: unique_slug(), display_name: "Original", status: :active}

      changeset =
        Tenant.admin_patch_changeset(tenant, %{
          "display_name" => "Renamed",
          "status" => "inactive"
        })

      assert changeset.valid?
      assert Ecto.Changeset.get_change(changeset, :display_name) == "Renamed"
      # :status was never cast -- no change key for it at all, not merely unchanged.
      refute Map.has_key?(changeset.changes, :status)
    end

    test "an attrs map with only display_name is a valid changeset" do
      tenant = %Tenant{slug: unique_slug(), display_name: "Original"}

      changeset = Tenant.admin_patch_changeset(tenant, %{"display_name" => "New Name"})

      assert changeset.valid?
    end
  end

  describe "status_changeset/2 (REQ-075)" do
    test "casts status but structurally cannot write display_name" do
      tenant = %Tenant{slug: unique_slug(), display_name: "Original", status: :active}

      changeset =
        Tenant.status_changeset(tenant, %{"status" => "inactive", "display_name" => "Renamed"})

      assert changeset.valid?
      assert Ecto.Changeset.get_change(changeset, :status) == :inactive
      refute Map.has_key?(changeset.changes, :display_name)
    end

    test "status is required (an explicit nil in attrs is rejected)" do
      tenant = %Tenant{slug: unique_slug(), display_name: "Original", status: :active}

      changeset = Tenant.status_changeset(tenant, %{"status" => nil})

      refute changeset.valid?
      assert %{status: _} = errors_on(changeset)
    end
  end

  describe "settings_changeset/2 (REQ-280)" do
    test "casts settings but is structurally incapable of touching status/slug/idp_realm_id/display_name" do
      tenant = %Tenant{
        slug: unique_slug(),
        display_name: "Original",
        status: :active,
        idp_realm_id: "realm-x"
      }

      changeset =
        Tenant.settings_changeset(tenant, %{
          "settings" => %{"app_name" => "Acme"},
          "status" => "inactive",
          "slug" => "hijacked-slug",
          "idp_realm_id" => "hijacked-realm",
          "display_name" => "Hijacked"
        })

      assert changeset.valid?
      assert Ecto.Changeset.get_change(changeset, :settings) == %{"app_name" => "Acme"}
      # None of these were ever cast -- no change key at all, not merely unchanged.
      refute Map.has_key?(changeset.changes, :status)
      refute Map.has_key?(changeset.changes, :slug)
      refute Map.has_key?(changeset.changes, :idp_realm_id)
      refute Map.has_key?(changeset.changes, :display_name)
    end

    test "an absent/nil settings value is a valid changeset (tenant configured nothing yet)" do
      tenant = %Tenant{slug: unique_slug(), display_name: "Original"}

      changeset = Tenant.settings_changeset(tenant, %{})

      assert changeset.valid?
      refute Map.has_key?(changeset.changes, :settings)
    end

    test "an unrecognized top-level key is rejected at write time with a typed error naming the key" do
      tenant = %Tenant{slug: unique_slug(), display_name: "Original"}

      changeset =
        Tenant.settings_changeset(tenant, %{"settings" => %{"unknown_key" => "value"}})

      refute changeset.valid?
      errors = errors_on(changeset)
      assert %{settings: [message]} = errors
      assert message =~ "unrecognized tenant setting key"
      assert message =~ "unknown_key"
    end

    test "app_name: a valid value round-trips through the database" do
      tenant = insert_tenant!()

      {:ok, updated} =
        tenant
        |> Tenant.settings_changeset(%{"settings" => %{"app_name" => "Acme Corp"}})
        |> Repo.update()

      reloaded = Repo.get!(Tenant, updated.id)
      assert reloaded.settings == %{"app_name" => "Acme Corp"}
    end

    test "app_name: a non-string value is rejected" do
      tenant = insert_tenant!()

      changeset =
        Tenant.settings_changeset(tenant, %{"settings" => %{"app_name" => 12345}})

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "app_name: exceeding the 100-character bound is rejected" do
      tenant = insert_tenant!()
      too_long = String.duplicate("a", 101)

      changeset =
        Tenant.settings_changeset(tenant, %{"settings" => %{"app_name" => too_long}})

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "logo_url: a valid absolute https URL round-trips through the database" do
      tenant = insert_tenant!()

      {:ok, updated} =
        tenant
        |> Tenant.settings_changeset(%{
          "settings" => %{"logo_url" => "https://example.com/logo.png"}
        })
        |> Repo.update()

      reloaded = Repo.get!(Tenant, updated.id)
      assert reloaded.settings == %{"logo_url" => "https://example.com/logo.png"}
    end

    test "logo_url: a relative path (not an absolute http(s) URL) is rejected" do
      tenant = insert_tenant!()

      changeset =
        Tenant.settings_changeset(tenant, %{"settings" => %{"logo_url" => "/relative/path.png"}})

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "logo_url: a non-http(s) scheme is rejected" do
      tenant = insert_tenant!()

      changeset =
        Tenant.settings_changeset(tenant, %{
          "settings" => %{"logo_url" => "ftp://example.com/logo.png"}
        })

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "brand_colors: a valid #RRGGBB primary color round-trips through the database" do
      tenant = insert_tenant!()

      # #1864AB (a dark blue) meets the WCAG AA 4.5:1 contrast minimum
      # (REQ-382) against both tokens.css reference backgrounds; #228be6
      # (this test's fixture before REQ-382) does not (~3.4:1/~3.6:1) and is
      # covered by the WCAG-rejection tests below instead.
      {:ok, updated} =
        tenant
        |> Tenant.settings_changeset(%{
          "settings" => %{"brand_colors" => %{"primary" => "#1864AB"}}
        })
        |> Repo.update()

      reloaded = Repo.get!(Tenant, updated.id)
      assert reloaded.settings == %{"brand_colors" => %{"primary" => "#1864AB"}}
    end

    test "brand_colors: a non-hex-format value is rejected" do
      tenant = insert_tenant!()

      changeset =
        Tenant.settings_changeset(tenant, %{
          "settings" => %{"brand_colors" => %{"primary" => "blue"}}
        })

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "brand_colors: an unrecognized inner key is rejected, naming the key" do
      tenant = insert_tenant!()

      changeset =
        Tenant.settings_changeset(tenant, %{
          "settings" => %{"brand_colors" => %{"tertiary" => "#228be6"}}
        })

      refute changeset.valid?
      assert %{settings: [message]} = errors_on(changeset)
      assert message =~ "tertiary"
    end

    test "brand_colors: allowed keys are exactly primary and secondary (REQ-585)" do
      assert Tenant.brand_colors_allowed_keys() == ["primary", "secondary"]
    end

    test "brand_colors: a valid secondary, alone or with primary, is accepted (REQ-585)" do
      tenant = insert_tenant!()

      for bc <- [
            %{"secondary" => "#1971C2"},
            %{"primary" => "#1864AB", "secondary" => "#1971C2"}
          ] do
        changeset = Tenant.settings_changeset(tenant, %{"settings" => %{"brand_colors" => bc}})
        assert changeset.valid?, inspect(errors_on(changeset))
      end
    end

    test "brand_colors: non-hex secondary values are refused, naming the key (REQ-585)" do
      tenant = insert_tenant!()

      for bad <- ["red", "#FFF", "#GG0000", 123] do
        changeset =
          Tenant.settings_changeset(tenant, %{
            "settings" => %{"brand_colors" => %{"secondary" => bad}}
          })

        refute changeset.valid?
        assert %{settings: [message]} = errors_on(changeset)
        assert message =~ "brand_colors.secondary"
        assert message =~ "hex"
      end
    end

    test "brand_colors: secondary gets the same contrast verdict as primary (REQ-585)" do
      tenant = insert_tenant!()

      verdict = fn key ->
        changeset =
          Tenant.settings_changeset(tenant, %{
            "settings" => %{"brand_colors" => %{key => "#FFFF00"}}
          })

        refute changeset.valid?
        assert %{settings: [message]} = errors_on(changeset)
        message
      end

      primary = verdict.("primary")
      secondary = verdict.("secondary")
      assert secondary =~ "brand_colors.secondary"

      assert String.replace(secondary, "brand_colors.secondary", "brand_colors.primary") ==
               primary
    end

    test "locales: a valid non-empty list of locale codes round-trips through the database" do
      tenant = insert_tenant!()

      {:ok, updated} =
        tenant
        |> Tenant.settings_changeset(%{"settings" => %{"locales" => ["en", "en-US"]}})
        |> Repo.update()

      reloaded = Repo.get!(Tenant, updated.id)
      assert reloaded.settings == %{"locales" => ["en", "en-US"]}
    end

    test "locales: a non-list value is rejected" do
      tenant = insert_tenant!()

      changeset =
        Tenant.settings_changeset(tenant, %{"settings" => %{"locales" => "en"}})

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "locales: an empty list is rejected" do
      tenant = insert_tenant!()

      changeset = Tenant.settings_changeset(tenant, %{"settings" => %{"locales" => []}})

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "default_locale: a valid value that is a member of locales round-trips through the database" do
      tenant = insert_tenant!()

      {:ok, updated} =
        tenant
        |> Tenant.settings_changeset(%{
          "settings" => %{"locales" => ["en", "fr"], "default_locale" => "fr"}
        })
        |> Repo.update()

      reloaded = Repo.get!(Tenant, updated.id)
      assert reloaded.settings == %{"locales" => ["en", "fr"], "default_locale" => "fr"}
    end

    test "default_locale: a value not present in locales is rejected" do
      tenant = insert_tenant!()

      changeset =
        Tenant.settings_changeset(tenant, %{
          "settings" => %{"locales" => ["en"], "default_locale" => "fr"}
        })

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "default_locale: a wrong-type value is rejected" do
      tenant = insert_tenant!()

      changeset =
        Tenant.settings_changeset(tenant, %{"settings" => %{"default_locale" => 42}})

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "REQ-595 A1 / REQ-703 TZ-1 / T-1640 W1 / T-4605 S8: the closed vocabulary is exactly the twenty-three keys" do
      assert Enum.sort(Letflow.Identity.TenantSettings.allowed_keys()) ==
               Enum.sort(
                 ~w(app_name logo_url brand_colors locales default_locale signatory_name signatory_title timezone ui.document_layout_default notifications.email_copy module_upgrade.window notifications.outbound_cap_per_hour notifications.outbound_cap_per_day org.flat country leave.days_per_year leave.public_holidays stock.conclusion_warning_days stock.conclusion_warning_user_ids assets.count_signer_role assets.count_freeze_limit_minutes assets.expiry_lead_days hr.unlinked_kinds)
               )
    end

    test "T-4218 T-1..T-4: country is a code with a pack; leave days never below the minimum" do
      tenant = insert_tenant!()
      ok = fn st -> Tenant.settings_changeset(tenant, %{"settings" => st}).valid? end

      assert ok.(%{"country" => "KZ"})
      assert ok.(%{"country" => nil})
      for bad <- ["UZ", "kz", "KAZ", 7], do: refute(ok.(%{"country" => bad}))

      assert ok.(%{"leave.days_per_year" => 24})
      assert ok.(%{"leave.days_per_year" => 25})
      assert ok.(%{"leave.days_per_year" => nil})
      for bad <- [23, "24", 24.0, -1, 0, 367], do: refute(ok.(%{"leave.days_per_year" => bad}))
      # a company without a country reads the KZ minimum
      refute ok.(%{"leave.days_per_year" => 23})

      cs = Tenant.settings_changeset(tenant, %{"settings" => %{"leave.days_per_year" => 23}})
      assert inspect(errors_on(cs)) =~ "legal minimum of 24 calendar_days for KZ"
    end

    test "T-2592 CAP-1: a tenant may LOWER its own outbound send cap" do
      tenant = insert_tenant!()

      changeset =
        Tenant.settings_changeset(tenant, %{
          "settings" => %{
            "notifications.outbound_cap_per_hour" => 10,
            "notifications.outbound_cap_per_day" => 100
          }
        })

      assert changeset.valid?, "a tenant that lowers its own cap must be able to write it"
    end

    test "T-2592 CAP-2: a cap above the platform ceiling is refused" do
      tenant = insert_tenant!()
      ceiling = Tenant.outbound_cap_ceiling()

      changeset =
        Tenant.settings_changeset(tenant, %{
          "settings" => %{"notifications.outbound_cap_per_hour" => ceiling.per_hour + 1}
        })

      refute changeset.valid?
      assert %{settings: [_]} = errors_on(changeset)
    end

    test "T-2592 CAP-3: a malformed cap is refused" do
      tenant = insert_tenant!()

      for bad <- [0, -1, "60", 1.5] do
        changeset =
          Tenant.settings_changeset(tenant, %{
            "settings" => %{"notifications.outbound_cap_per_day" => bad}
          })

        refute changeset.valid?, "#{inspect(bad)} must not be a cap"
      end

      # nil means "absent": the platform ceiling applies.
      changeset =
        Tenant.settings_changeset(tenant, %{
          "settings" => %{"notifications.outbound_cap_per_day" => nil}
        })

      assert changeset.valid?
    end

    test "T-3259 CAP-5: defaults 60 and 500 with the env unset" do
      assert Application.get_env(:letflow, :outbound_caps, []) |> Keyword.get(:per_hour) == nil
      assert Tenant.outbound_cap_ceiling() == %{per_hour: 60, per_day: 500}
      assert Tenant.outbound_caps(%{}) == {60, 500}
    end

    test "T-3259 CAP-7: env values are parsed; bad values are refused naming the variable" do
      assert {:ok, nil} = Tenant.parse_outbound_cap_env("V", nil)
      assert {:ok, nil} = Tenant.parse_outbound_cap_env("V", "")
      assert {:ok, 1000} = Tenant.parse_outbound_cap_env("V", "1000")

      for bad <- ["0", "-5", "abc", "10x", "1.5", " 7"] do
        assert {:error, msg} = Tenant.parse_outbound_cap_env("LETFLOW_X", bad)
        assert msg =~ "LETFLOW_X"
        refute msg =~ bad
      end
    end

    test "T-2592 CAP-4: the caps a tenant asks for are clamped to the ceiling" do
      ceiling = Tenant.outbound_cap_ceiling()

      assert Tenant.outbound_caps(%{"notifications.outbound_cap_per_hour" => 10}) ==
               {10, ceiling.per_day}

      assert Tenant.outbound_caps(%{"notifications.outbound_cap_per_hour" => 10_000}) ==
               {ceiling.per_hour, ceiling.per_day}

      assert Tenant.outbound_caps(%{}) == {ceiling.per_hour, ceiling.per_day}
      assert Tenant.outbound_caps(nil) == {ceiling.per_hour, ceiling.per_day}
    end

    test "T-1640 W1b: module_upgrade.window takes nil or a valid {start, end}" do
      tenant = insert_tenant!()

      for ok <- [
            nil,
            %{"start" => "22:00", "end" => "04:00"},
            %{"start" => "00:00", "end" => "23:59"}
          ] do
        assert Tenant.settings_changeset(tenant, %{"settings" => %{"module_upgrade.window" => ok}}).valid?
      end
    end

    @tag timeout: 60_000
    test "T-1640 W2: malformed windows are refused without echoing the value" do
      tenant = insert_tenant!()

      bad = [
        %{"start" => "09:00"},
        %{"start" => "09:00", "end" => "10:00", "extra" => "x"},
        %{"start" => "24:00", "end" => "10:00"},
        %{"start" => "9:00", "end" => "10:00"},
        %{"start" => "09:60", "end" => "10:00"},
        %{"start" => "09:00", "end" => "09:00"},
        %{"start" => 900, "end" => "10:00"},
        "22:00-04:00",
        42
      ]

      for b <- bad do
        cs = Tenant.settings_changeset(tenant, %{"settings" => %{"module_upgrade.window" => b}})
        refute cs.valid?
        assert %{settings: [msg]} = errors_on(cs)
        assert msg =~ "module_upgrade.window must be"
        refute msg =~ "22:00"
      end
    end

    test "T-1571 E3/E4: notifications.email_copy takes true, false or nil only" do
      tenant = insert_tenant!()

      for ok <- [true, false, nil] do
        assert Tenant.settings_changeset(tenant, %{
                 "settings" => %{"notifications.email_copy" => ok}
               }).valid?
      end

      for bad <- ["yes", 1] do
        cs =
          Tenant.settings_changeset(tenant, %{"settings" => %{"notifications.email_copy" => bad}})

        refute cs.valid?
      end
    end

    test "REQ-703 TZ-2a..e: an unknown, malformed or non-string timezone is refused with one error" do
      tenant = insert_tenant!()

      for bad <- ["Mars/Olympus", "ALMT", "", String.duplicate("a", 65), 5] do
        changeset = Tenant.settings_changeset(tenant, %{"settings" => %{"timezone" => bad}})
        refute changeset.valid?
        assert changeset.errors[:settings] |> elem(0) == "timezone must be an IANA time zone name"
        assert [_] = Keyword.get_values(changeset.errors, :settings)
      end
    end

    test "REQ-703 TZ-2f/g: known zones are accepted and nil clears" do
      tenant = insert_tenant!()

      for ok <- ["Asia/Almaty", "Asia/Tokyo", "Europe/Berlin", "UTC", nil] do
        assert Tenant.settings_changeset(tenant, %{"settings" => %{"timezone" => ok}}).valid?
      end
    end

    test "REQ-703 TZ-2h: no timezone key means no pg_timezone_names query" do
      tenant = insert_tenant!()
      test_pid = self()
      id = {:tz_probe, make_ref()}

      :telemetry.attach(
        id,
        [:letflow, :repo, :query],
        fn _e, _m, meta, _c -> send(test_pid, {:q, meta[:query]}) end,
        nil
      )

      on_exit(fn -> :telemetry.detach(id) end)

      assert Tenant.settings_changeset(tenant, %{"settings" => %{"app_name" => "Acme"}}).valid?
      refute_received {:q, "SELECT EXISTS" <> _}
    end

    test "REQ-595 V1: valid signatory values are accepted, nil clears" do
      tenant = insert_tenant!()
      max = String.duplicate("я", 100)

      for settings <- [
            %{"signatory_name" => "Aigul Nurpeisova"},
            %{"signatory_title" => "Director of Certification"},
            %{
              "signatory_name" => "Aigul Nurpeisova",
              "signatory_title" => "Director of Certification"
            },
            %{"signatory_name" => max, "signatory_title" => max},
            %{"signatory_name" => nil},
            %{"signatory_title" => nil}
          ] do
        changeset = Tenant.settings_changeset(tenant, %{"settings" => settings})
        assert changeset.valid?, "expected valid: #{inspect(settings)}"
      end
    end

    test "REQ-595 V2: invalid signatory values are refused naming the key" do
      tenant = insert_tenant!()

      for key <- ["signatory_name", "signatory_title"],
          value <- ["", "   ", String.duplicate("a", 101), "a\nb", "a\tb", "a\x7Fb", 42, <<255>>] do
        changeset = Tenant.settings_changeset(tenant, %{"settings" => %{key => value}})
        refute changeset.valid?, "expected invalid: #{key}=#{inspect(value)}"
        assert %{settings: [msg]} = errors_on(changeset)
        assert msg =~ key
      end
    end

    defp insert_tenant! do
      {:ok, tenant} =
        Repo.insert(%Tenant{slug: unique_slug(), display_name: "Original"})

      tenant
    end
  end

  defp errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Regex.replace(~r"%{(\w+)}", msg, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end

  describe "reserved slugs (T-1861)" do
    test "reserved_slug?/1 matches pwa trimmed and case-insensitively, nothing else" do
      assert "pwa" in Tenant.reserved_slugs()
      assert Tenant.reserved_slug?("pwa")
      assert Tenant.reserved_slug?(" PwA ")
      refute Tenant.reserved_slug?("pwa2")
      refute Tenant.reserved_slug?("acme")
      refute Tenant.reserved_slug?(nil)
    end

    test "create_changeset refuses a reserved slug and accepts a normal one" do
      attrs = %{"display_name" => "X"}

      for slug <- ["pwa", "PWA"] do
        cs = Tenant.create_changeset(%Tenant{}, Map.put(attrs, "slug", slug), :disabled)
        refute cs.valid?
        assert {"is reserved", _} = cs.errors[:slug]
      end

      assert Tenant.create_changeset(%Tenant{}, Map.put(attrs, "slug", "acme"), :disabled).valid?
    end

    test "Identity.create_tenant/1 refuses pwa and writes nothing" do
      assert {:error, %Ecto.Changeset{}} =
               Letflow.Identity.create_tenant(%{"slug" => "pwa", "display_name" => "X"})

      assert {:error, :not_found} = Letflow.Identity.get_tenant_by_slug("pwa")
    end

    test "provisioning_changeset refuses a reserved slug" do
      cs =
        Tenant.provisioning_changeset(%Tenant{}, %{
          id: Ecto.UUID.generate(),
          slug: "pwa",
          display_name: "X"
        })

      refute cs.valid?
    end
  end

  test "R3 reserved company labels are exact and case insensitive" do
    labels = ~w(auth app www pwa api qa staging mail send rsend demo admin status)
    assert Tenant.reserved_slugs() == labels

    for label <- labels do
      assert Tenant.reserved_slug?(" " <> String.upcase(label) <> " ")
    end

    for label <- ~w(auth2 pwa2 acme), do: refute(Tenant.reserved_slug?(label))
  end

  describe "REQ-943 part 5: a new tenant carries the default country" do
    test "T1 create_changeset puts settings with country KZ" do
      cs =
        Tenant.create_changeset(%Tenant{}, %{slug: unique_slug(), display_name: "T"}, :disabled)

      assert Ecto.Changeset.get_change(cs, :settings) == %{"country" => "KZ"}
    end

    test "T2 provisioning_changeset the same" do
      cs =
        Tenant.provisioning_changeset(%Tenant{}, %{
          id: Ecto.UUID.generate(),
          slug: unique_slug(),
          display_name: "T"
        })

      assert Ecto.Changeset.get_change(cs, :settings) == %{"country" => "KZ"}
    end

    test "T3 a country in attrs is not cast" do
      attrs = %{
        slug: unique_slug(),
        display_name: "T",
        country: "XX",
        settings: %{"country" => "XX"}
      }

      cs = Tenant.create_changeset(%Tenant{}, attrs, :disabled)
      assert Ecto.Changeset.get_change(cs, :settings) == %{"country" => "KZ"}

      pcs = Tenant.provisioning_changeset(%Tenant{}, Map.put(attrs, :id, Ecto.UUID.generate()))
      assert Ecto.Changeset.get_change(pcs, :settings) == %{"country" => "KZ"}
    end

    test "T4 the rows read back from the database carry the country" do
      slug = unique_slug()
      assert {:ok, t} = Letflow.Identity.create_tenant(%{"slug" => slug, "display_name" => "T"})
      assert Repo.get!(Tenant, t.id).settings == %{"country" => "KZ"}

      pslug = unique_slug()

      assert {:ok, p} =
               Letflow.Identity.create_provisioned_tenant(%{
                 id: Ecto.UUID.generate(),
                 slug: pslug,
                 display_name: "P"
               })

      assert Repo.get!(Tenant, p.id).settings == %{"country" => "KZ"}
      assert Letflow.CountryPack.country_of(Repo.get!(Tenant, p.id)) == "KZ"
    end
  end
end
