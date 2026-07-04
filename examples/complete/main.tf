# The module's full infrastructure surface on one shared plan: a Python API with Application
# Insights AAD ingestion, always_on, health checks, CORS and a TLS 1.3 floor, next to a docker
# app pulled from a public registry, with file-system logging and an auto-heal rule. Backup,
# blob-shipped logs, and storage mounts are exposed by the module but not exercised here (all
# need caller-owned secrets: SAS URLs and share keys). The API package is pushed by the CI
# deploy stage. Applied then destroyed in one CI run.
locals {
  location    = lookup(var.regions, var.loc, "uksouth")
  rg_name     = "rg-${var.short}-${var.loc}-${terraform.workspace}-004"
  law_name    = "log-${var.short}-${var.loc}-${terraform.workspace}-004"
  appi_name   = "appi-${var.short}-${var.loc}-${terraform.workspace}-004"
  api_name    = "app-api-${var.short}-${var.loc}-${terraform.workspace}-004"
  docker_name = "app-docker-${var.short}-${var.loc}-${terraform.workspace}-004"
  plan_name   = "asp-shared-${var.short}-${var.loc}-${terraform.workspace}-004"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azurerm-linux-web-app" }
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 4.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

module "log_analytics" {
  source  = "libre-devops/log-analytics-workspace/azurerm"
  version = "~> 4.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  log_analytics_workspaces = { (local.law_name) = {} }
}

module "application_insights" {
  source  = "libre-devops/application-insights/azurerm"
  version = "~> 4.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  application_insights = {
    (local.appi_name) = {
      workspace_id = module.log_analytics.workspace_ids[local.law_name]
    }
  }
}

module "linux_web_app" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  service_plans = {
    (local.plan_name) = {
      sku_name = "B1"
    }
  }

  web_apps = {
    # The API: code deploy with a server-side build, App Insights with AAD ingestion, and the
    # site_config surface exercised.
    (local.api_name) = {
      service_plan_key = local.plan_name

      app_insights_connection_string       = module.application_insights.connection_strings[local.appi_name]
      app_insights_id                      = module.application_insights.ids[local.appi_name]
      grant_app_insights_metrics_publisher = true

      app_settings = { SCM_DO_BUILD_DURING_DEPLOYMENT = "true" }

      site_config = {
        always_on                         = true
        app_command_line                  = "python -m uvicorn main:app --host 0.0.0.0 --port 8000"
        health_check_path                 = "/api/health"
        health_check_eviction_time_in_min = 5
        http2_enabled                     = true
        minimum_tls_version               = "1.3"

        application_stack = { python_version = "3.12" }

        cors = {
          allowed_origins = ["https://portal.azure.com"]
        }
      }

      tags = { Component = "api" }
    }

    # The docker app: a public image, no code deploy at all, file-system logs, and an
    # auto-heal rule recycling the container on a burst of server errors.
    (local.docker_name) = {
      service_plan_key = local.plan_name

      logs = {
        detailed_error_messages = true
        failed_request_tracing  = true
        application_logs        = { file_system_level = "Information" }
        http_logs = {
          file_system = {
            retention_in_days = 3
            retention_in_mb   = 35
          }
        }
      }

      site_config = {
        always_on = true

        application_stack = {
          docker_image_name   = "nginxdemos/hello:latest"
          docker_registry_url = "https://index.docker.io"
        }

        auto_heal_setting = {
          action = { action_type = "Recycle" }
          trigger = {
            status_code = [{
              count             = 10
              interval          = "00:05:00"
              status_code_range = "500-599"
            }]
          }
        }
      }

      tags = { Component = "docker" }
    }
  }
}

output "api_default_hostname" {
  value = module.linux_web_app.default_hostnames[local.api_name]
}

output "api_web_app_name" {
  value = local.api_name
}

output "docker_default_hostname" {
  value = module.linux_web_app.default_hostnames[local.docker_name]
}

output "resource_group_name" {
  value = local.rg_name
}
