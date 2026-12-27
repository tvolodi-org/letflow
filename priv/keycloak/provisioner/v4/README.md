# Tenant realm template, version 4

`tenant-realm.json` is the realm the tenant provisioner clones for each new tenant (decision 0072 D2,
QA only). It is the v3 file with the realm role list replaced and the version raised. `v1`, `v2` and `v3`
are frozen; the rules in `../v2/README.md` (placeholders, `smtpServer` mandatory, first administrator,
what stays outside the template) and `../v3/README.md` (the `letflow-mobile` client) apply unchanged. The
version is the realm attribute `templateVersion` (`"4"`). The drift test
`test/letflow/keycloak_tenant_realm_template_v4_test.exs` reads the file only.

## What differs from v3

The realm roles are the thirteen role names of `Letflow.Api.Authorization.roles/0` minus `PLATFORM_ADMIN`
(platform authority lives in the platform tenant only): v3 had eight, v4 adds `MES_OPERATOR`,
`MES_SHIFT_LEAD`, `MES_QC_ANALYST` and `MES_QA_RELEASER`. Nothing else changes.

## Existing realms: never touched

Importing a template does not touch a realm that already exists. A realm created from v2 or v3 keeps the
roles it was created with; adding the four roles to such a realm is done by infra by hand.
