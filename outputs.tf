output "lake_name" {
  value = azurerm_storage_account.lake.name
}

output "lake_dfs_endpoint" {
  value = azurerm_storage_account.lake.primary_dfs_endpoint
}

output "containers" {
  value = [for c in azurerm_storage_container.layers : c.name]
}

output "key_vault_uri" {
  value = azurerm_key_vault.kv.vault_uri
}

output "pipeline_identity_client_id" {
  value = azurerm_user_assigned_identity.pipeline.client_id
}

output "data_factory_name" {
  value = azurerm_data_factory.adf.name
}

output "github_client_id" {
  value = azurerm_user_assigned_identity.github.client_id
}

output "tenant_id" {
  value = data.azurerm_client_config.current.tenant_id
}