<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure Linux Web App

Azure Linux web apps on App Service plans (dedicated B/S/P, App Service Environments) with secure
defaults, managed identities, and the full provider surface.

[![CI](https://github.com/libre-devops/terraform-azurerm-linux-web-app/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azurerm-linux-web-app/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azurerm-linux-web-app?sort=semver&label=release)](https://github.com/libre-devops/terraform-azurerm-linux-web-app/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azurerm-linux-web-app)](./LICENSE)

---

## Overview

```hcl
module "linux_web_app" {
  source  = "libre-devops/linux-web-app/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-dev-001"]
  location          = "uksouth"
  tags              = module.tags.tags

  web_apps = {
    "app-web-ldo-uks-dev-001" = {
      site_config = { application_stack = { python_version = "3.12" } }
    }
  }
}
```

That single entry gets a dedicated B1 plan, a system-assigned identity plus a user-assigned
identity the module creates (`"SystemAssigned, UserAssigned"`), and secure defaults the provider
does not give you: `https_only` on, FTP and WebDeploy basic auth off, `ftps_state` defaulted to
`Disabled`, and a `minimum_tls_version` floor of 1.2. Every default has an explicit override.

- **Plans as a map.** Multiple apps share a plan via `service_plan_key`, `service_plan_id`
  brings your own, `app_service_environment_id` places a plan on an ASE, and an app that
  references no plan gets its own B1 automatically.
- **Identity.** `identity` is the app's own identity: unset means SystemAssigned,
  `{ type = "None" }` means none, and `UserAssigned` or `"SystemAssigned, UserAssigned"` take
  `identity_ids`. The module also creates a user-assigned identity per app
  (`create_user_assigned_identity`, default `true`) and adds it to the app's identities; it is the
  identity for App Insights Entra ID ingestion and managed identity container registry pulls. An
  app with no identity at all sets `identity = { type = "None" }` and
  `create_user_assigned_identity = false`.
- **Deployment.** `zip_deploy_file` deploys a zipped app at apply. It uses the basic-auth
  publishing profile this module disables by default, so it also needs
  `webdeploy_publish_basic_authentication_enabled = true` plus `WEBSITE_RUN_FROM_PACKAGE` or
  `SCM_DO_BUILD_DURING_DEPLOYMENT` in `app_settings` (a validation enforces the pairing). Without
  basic auth, push the package with Entra ID after apply (`az webapp deployment source
  config-zip`), as this repo's CI does: apply, deploy, check every endpoint, destroy. Docker apps
  need no deploy: the platform pulls the image at create.
- **Application Insights, AAD-ingestion ready.** Pass the connection string and the AI id and
  the module wires the app setting, the AAD ingestion auth string, and the Monitoring Metrics
  Publisher grant (gated on a plan-known flag).
- **The full provider surface.** `application_stack` for every runtime plus docker,
  `auth_settings` and `auth_settings_v2` in full, the `logs` block (file system and blob),
  `auto_heal_setting` with all trigger shapes, backup, connection strings, sticky settings,
  storage mounts, IP restrictions with headers, and VNet integration.

## Upgrading from 5.0.x to 5.1.0

**System-assigned identity by default.** `identity` now follows the libre-devops standard: unset
means SystemAssigned. An app with `create_user_assigned_identity = false` and no `identity` had no
identity; it now gains a system-assigned identity in place on the next apply. To keep it without
one, add this line to the app:

```hcl
identity = { type = "None" }
```

An app on the defaults (the module-created user-assigned identity, attached as
`"SystemAssigned, UserAssigned"`) plans as it did on 5.0.x, and so does an app that sets `identity`
with `create_user_assigned_identity = false`.

`identity` no longer needs `create_user_assigned_identity = false`: the module-created identity is
added to what `identity` gives, so `identity = { type = "None" }` or a `UserAssigned` identity with
the default `create_user_assigned_identity = true` leaves the app with user-assigned identities
only. The plan also checks `identity`: `type` must be `None`, `SystemAssigned`, `UserAssigned` or
`"SystemAssigned, UserAssigned"`, and `identity_ids` is required for a `UserAssigned` type and not
allowed for the others.

## Upgrading from 4.x

Version 5 of this module requires azurerm `>= 5.0.0, < 6.0.0`.

azurerm 5 removed `site_config.application_stack.ruby_version`, as App Service has no supported
built-in Ruby stack; run Ruby from a container image through `application_stack.docker_image_name`
instead. Terraform would normally drop an object key the type no longer declares without an error,
so an app still setting `ruby_version` would quietly plan without its Ruby stack. The module
therefore still declares the key, only to fail the plan with that message when it is set.

azurerm 5 also dropped `VS2017` and `VS2019` from `remote_debugging_version`, leaving `VS2022`. The
module now rejects the two old values with a message naming `VS2022`, ahead of the provider's own
error. Every other input is unchanged.

azurerm 5 registers no resource providers by default. The module's resources need `Microsoft.Web`
and `Microsoft.ManagedIdentity`, plus `Microsoft.Authorization` when it grants the Application
Insights role; list them in the provider's `resource_providers_to_register`, as the examples do.

## Examples

- [`examples/minimal`](./examples/minimal) - the one-entry call above plus the two lines a code
  deploy needs (a startup command and `SCM_DO_BUILD_DURING_DEPLOYMENT`), applied and verified
  in CI.
- [`examples/complete`](./examples/complete) - a shared B1 plan hosting a FastAPI API (App
  Insights with AAD ingestion, always_on, health checks, CORS, TLS 1.3) next to a docker app
  from a public registry with file-system logs and an auto-heal rule.

Slots are a deliberate non-goal for now (`azurerm_linux_web_app_slot` is its own resource and
can compose with this module's outputs).

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `https_only` | `azurerm_linux_web_app` | Set `https_only` to true, so that plain HTTP requests are redirected to HTTPS. |
| `minimum_tls_1_2` | `azurerm_linux_web_app` | Set `minimum_tls_version` in `site_config` to 1.2 or 1.3, so that nobody can connect with TLS 1.0 or 1.1, which are no longer considered secure. |
| `ftp_off` | `azurerm_linux_web_app` | Set `ftps_state` in `site_config` to Disabled, so that nobody can change the app's files over FTP or FTPS. Ignore this if you still deploy over FTPS, and then use FtpsOnly and never AllAllowed. |
| `ftp_basic_auth_off` | `azurerm_linux_web_app` | Set `ftp_publish_basic_authentication_enabled` to false, so that nobody can sign in over FTP with the publishing user name and password. |
| `webdeploy_basic_auth_off` | `azurerm_linux_web_app` | Set `webdeploy_publish_basic_authentication_enabled` to false, so that a deployment signs in with Microsoft Entra ID and not with the publishing password. Ignore this if the app uses `zip_deploy_file`, which needs that password. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| AVD-AZU-0003 | app | App Service authentication not enabled | App authentication (Easy Auth) is app-specific and cannot be a module default: plenty of web apps are intentionally public or authenticate in application code. The module exposes the full auth_settings and auth_settings_v2 trees so callers that want platform auth can enable it; leaving it off by default is a deliberate choice, not an oversight. |
| AVD-AZU-0001 | app | Client certificates (mutual TLS) not required | Client certificate (mutual TLS) enforcement is app-specific: it breaks ordinary browser and API clients, so it cannot be a sensible default. The module exposes client_certificate_enabled/mode for apps that need it. |
| AVD-AZU-0005 | app | HTTP/2 not enabled | HTTP/2 is a per-app performance choice, not a security control, and defaulting it on can surprise clients. The module exposes site_config.http2_enabled for callers that want it. |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Where the finding is out of this module's
scope, point the justification at the Libre DevOps module that does address it (for example the
private-endpoint module). Both the file and this table are reviewed in the pull request.
