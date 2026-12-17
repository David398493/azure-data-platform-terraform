# El servicio, con su propia identidad
resource "azurerm_data_factory" "adf" {
  name                = "adf-davidplat-dev01"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  tags                = local.tags

  identity {
    type = "SystemAssigned"
  }
}

# Permiso: ADF puede leer y escribir en el lago
resource "azurerm_role_assignment" "adf_lake" {
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_data_factory.adf.identity[0].principal_id
}

# Conexión al lago (sin llaves: usa la identidad)
resource "azurerm_data_factory_linked_service_data_lake_storage_gen2" "lake" {
  name                 = "ls_lake"
  data_factory_id      = azurerm_data_factory.adf.id
  url                  = azurerm_storage_account.lake.primary_dfs_endpoint
  use_managed_identity = true
}

# Origen: el CSV en bronze
resource "azurerm_data_factory_dataset_delimited_text" "bronze_csv" {
  name                = "ds_bronze_test_csv"
  data_factory_id     = azurerm_data_factory.adf.id
  linked_service_name = azurerm_data_factory_linked_service_data_lake_storage_gen2.lake.name
  column_delimiter    = ","
  row_delimiter       = "\n"
  first_row_as_header = true

  azure_blob_fs_location {
    file_system = "bronze"
    path        = "raw"
    filename    = "test.csv"
  }
}

# Destino: Parquet en silver
resource "azurerm_data_factory_dataset_parquet" "silver_parquet" {
  name                = "ds_silver_test_parquet"
  data_factory_id     = azurerm_data_factory.adf.id
  linked_service_name = azurerm_data_factory_linked_service_data_lake_storage_gen2.lake.name
  compression_codec   = "snappy"

  azure_blob_fs_location {
    file_system = "silver"
    path        = "test"
    filename    = "test.parquet"
  }
}

# El pipeline: una actividad Copy de CSV a Parquet
resource "azurerm_data_factory_pipeline" "bronze_to_silver" {
  name            = "pl_bronze_to_silver"
  data_factory_id = azurerm_data_factory.adf.id

  activities_json = jsonencode([{
    name    = "CopyCsvToParquet"
    type    = "Copy"
    inputs  = [{ referenceName = azurerm_data_factory_dataset_delimited_text.bronze_csv.name, type = "DatasetReference" }]
    outputs = [{ referenceName = azurerm_data_factory_dataset_parquet.silver_parquet.name, type = "DatasetReference" }]
    typeProperties = {
      source = {
        type          = "DelimitedTextSource"
        storeSettings = { type = "AzureBlobFSReadSettings" }
        formatSettings = {
          type                  = "DelimitedTextReadSettings"
          compressionProperties = null
        }
      }
      sink = {
        type           = "ParquetSink"
        storeSettings  = { type = "AzureBlobFSWriteSettings" }
        formatSettings = { type = "ParquetWriteSettings" }
      }
    }
  }])
}