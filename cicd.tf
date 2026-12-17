# Identidad que usará GitHub Actions
resource "azurerm_user_assigned_identity" "github" {
  name                = "id-github-${var.project}-${var.env}"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  tags                = local.tags
}

# Confía en tokens de GitHub para pull requests de ESTE repo
resource "azurerm_federated_identity_credential" "github_pr" {
  name                = "github-pull-request"
  resource_group_name = azurerm_resource_group.rg.name
  parent_id           = azurerm_user_assigned_identity.github.id
  audience            = ["api://AzureADTokenExchange"]
  issuer              = "https://token.actions.githubusercontent.com"
  subject             = "repo:${var.github_repo}:pull_request"
}

# ... y para ejecuciones manuales desde la rama main
resource "azurerm_federated_identity_credential" "github_main" {
  name                = "github-main"
  resource_group_name = azurerm_resource_group.rg.name
  parent_id           = azurerm_user_assigned_identity.github.id
  audience            = ["api://AzureADTokenExchange"]
  issuer              = "https://token.actions.githubusercontent.com"
  subject             = "repo:${var.github_repo}:ref:refs/heads/main"
}

# --- Permisos: solo lo necesario para hacer PLAN (no apply) ---

# Leer todos los recursos de la suscripción
resource "azurerm_role_assignment" "github_reader" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
}

# Leer y bloquear el state remoto
resource "azurerm_role_assignment" "github_tfstate" {
  scope                = "${data.azurerm_subscription.current.id}/resourceGroups/rg-tfstate/providers/Microsoft.Storage/storageAccounts/sttfstatedrm1612"
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
}

# Leer propiedades de datos del lago (sin llaves)
resource "azurerm_role_assignment" "github_lake" {
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
}