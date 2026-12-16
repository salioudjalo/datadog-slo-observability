terraform {
  required_version = ">= 1.5.0"

  required_providers {
    datadog = {
      source  = "DataDog/datadog"
      version = "~> 3.0"
    }
  }
}

# Credentials come from the environment, never from files:
#   export DD_API_KEY=...   export DD_APP_KEY=...
provider "datadog" {
  api_url = var.datadog_api_url
}
