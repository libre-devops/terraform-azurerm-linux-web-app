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

Terraform module for Azure Linux web apps on App Service plans (dedicated B/S/P, App Service
Environments), in the Libre DevOps style: fast to get going, secure by default, flexible when
it matters.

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

That single entry gets a dedicated B1 plan, a user-assigned identity attached as
"SystemAssigned, UserAssigned", and secure defaults the provider does not give you:
`https_only` on, FTP and WebDeploy basic auth OFF, `ftps_state` defaulted to `Disabled`, and a
`minimum_tls_version` floor of 1.2. Every default has an explicit override.

- **Plans as a map.** Multiple apps share a plan via `service_plan_key`, `service_plan_id`
  brings your own, `app_service_environment_id` places a plan on an ASE, and an app that
  references no plan gets its own B1 automatically.
- **Identity in every shape.** The module-created UAI default (both kinds live), bring your
  own of any type, or none at all; the identity powers App Insights AAD ingestion and
  managed-identity container registry pulls.
- **A deploy story with its eyes open.** `zip_deploy_file` genuinely works here (verified live,
  unlike the flex module where it is broken): a B1 web app fed a zipped app through
  `zip_deploy_file` deployed and answered on the first curl. It relies on the basic-auth
  publishing profile this module disables by default, so opting in also needs
  `webdeploy_publish_basic_authentication_enabled = true` plus `WEBSITE_RUN_FROM_PACKAGE` or
  `SCM_DO_BUILD_DURING_DEPLOYMENT` (a validation enforces the pairing). Because that basic-auth
  surface is a credential you would rather not carry, the honest default is the AAD push after
  apply: `az webapp deployment source config-zip`, which is
  exactly what this repo's staged CI does (apply, deploy with a fresh login, curl every
  endpoint as the real gate, destroy). Docker apps need no deploy at all: the platform pulls
  the image at create.
- **Application Insights, AAD-ingestion ready.** Pass the connection string and the AI id and
  the module wires the app setting, the AAD ingestion auth string, and the Monitoring Metrics
  Publisher grant (gated on a plan-known flag).
- **The full provider surface.** `application_stack` for every runtime plus docker,
  `auth_settings` and `auth_settings_v2` in full, the `logs` block (file system and blob),
  `auto_heal_setting` with all trigger shapes, backup, connection strings, sticky settings,
  storage mounts, IP restrictions with headers, and VNet integration.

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
