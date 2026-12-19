variable "project" {
  type    = string
  default = "dataplatform"
}

variable "env" {
  type    = string
  default = "dev"
}

variable "location" {
  type    = string
  default = "eastus2"
}

variable "alert_email" {
  type        = string
  description = "Correo para alertas de presupuesto"
}

variable "monthly_budget" {
  type    = number
  default = 10
}

locals {
  tags = {
    project    = var.project
    env        = var.env
    owner      = "david"
    managed_by = "terraform"
    repo       = "azure-data-platform-terraform"
  }
  layers = ["bronze", "silver", "gold"]
}

variable "github_repo" {
  type    = string
  default = "David398493@186217713/azure-data-platform-terraform@1500778341"
}