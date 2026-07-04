# Minimal call, and the module's whole point: one entry with nothing but a runtime gets a
# dedicated B1 plan, a user-assigned identity, and secure defaults (https_only, basic auth
# off). SCM_DO_BUILD_DURING_DEPLOYMENT and the startup command are the only app specifics: the
# CI deploy stage pushes app/ with the AAD path and Oryx builds it server-side. Applied then
# destroyed in one CI run.
locals {
  location = lookup(var.regions, var.loc, "uksouth")
  rg_name  = "rg-${var.short}-${var.loc}-${terraform.workspace}-003"
  app_name = "app-web-${var.short}-${var.loc}-${terraform.workspace}-003"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 4.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

module "linux_web_app" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  web_apps = {
    (local.app_name) = {
      app_settings = { SCM_DO_BUILD_DURING_DEPLOYMENT = "true" }

      site_config = {
        app_command_line  = "python -m uvicorn main:app --host 0.0.0.0 --port 8000"
        application_stack = { python_version = "3.12" }
      }
    }
  }
}

output "default_hostname" {
  value = module.linux_web_app.default_hostnames[local.app_name]
}

output "resource_group_name" {
  value = local.rg_name
}

output "web_app_name" {
  value = local.app_name
}
