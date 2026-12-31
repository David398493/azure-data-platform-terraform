# --- 1. Dataset de la lista de control (JSON, fijo) ---
resource "azurerm_data_factory_custom_dataset" "config_tables" {
  name            = "ds_config_tables"
  data_factory_id = azurerm_data_factory.adf.id
  type            = "Json"

  linked_service {
    name = azurerm_data_factory_linked_service_data_lake_storage_gen2.lake.name
  }

  type_properties_json = jsonencode({
    location = {
      type       = "AzureBlobFSLocation"
      fileSystem = "bronze"
      folderPath = "_config"
      fileName   = "tables.json"
    }
  })
}

# --- 2. Dataset genérico de origen: cualquier CSV en bronze ---
resource "azurerm_data_factory_dataset_delimited_text" "bronze_csv_param" {
  name                = "ds_bronze_csv"
  data_factory_id     = azurerm_data_factory.adf.id
  linked_service_name = azurerm_data_factory_linked_service_data_lake_storage_gen2.lake.name
  column_delimiter    = ","
  row_delimiter       = "\n"
  first_row_as_header = true

  parameters = {
    folder = ""
    file   = ""
  }

  azure_blob_fs_location {
    file_system              = "bronze"
    path                     = "@dataset().folder"
    filename                 = "@dataset().file"
    dynamic_path_enabled     = true
    dynamic_filename_enabled = true
  }
}

# --- 3. Dataset genérico de destino: cualquier Parquet en silver ---
resource "azurerm_data_factory_dataset_parquet" "silver_parquet_param" {
  name                = "ds_silver_parquet"
  data_factory_id     = azurerm_data_factory.adf.id
  linked_service_name = azurerm_data_factory_linked_service_data_lake_storage_gen2.lake.name
  compression_codec   = "snappy"

  parameters = {
    folder = ""
    file   = ""
  }

  azure_blob_fs_location {
    file_system              = "silver"
    path                     = "@dataset().folder"
    filename                 = "@dataset().file"
    dynamic_path_enabled     = true
    dynamic_filename_enabled = true
  }
}
# --- 4. Pipeline guiado por metadatos ---
resource "azurerm_data_factory_pipeline" "metadata_ingest" {
  name            = "pl_metadata_ingest"
  data_factory_id = azurerm_data_factory.adf.id

  activities_json = jsonencode([
    {
      name = "LookupTables"
      type = "Lookup"
      typeProperties = {
        source = {
          type          = "JsonSource"
          storeSettings = { type = "AzureBlobFSReadSettings" }
          formatSettings = {
            type                  = "JsonReadSettings"
            compressionProperties = null
          }
        }
        dataset = {
          referenceName = azurerm_data_factory_custom_dataset.config_tables.name
          type          = "DatasetReference"
        }
        firstRowOnly = false
      }
    },
    {
      name      = "FilterEnabled"
      type      = "Filter"
      dependsOn = [{ activity = "LookupTables", dependencyConditions = ["Succeeded"] }]
      typeProperties = {
        items     = { value = "@activity('LookupTables').output.value", type = "Expression" }
        condition = { value = "@equals(item().enabled, true)", type = "Expression" }
      }
    },
    {
      name      = "ForEachTable"
      type      = "ForEach"
      dependsOn = [{ activity = "FilterEnabled", dependencyConditions = ["Succeeded"] }]
      typeProperties = {
        items        = { value = "@activity('FilterEnabled').output.Value", type = "Expression" }
        isSequential = false
        batchCount   = 4
        activities = [
          {
            name = "CopyTableToSilver"
            type = "Copy"
            inputs = [{
              referenceName = azurerm_data_factory_dataset_delimited_text.bronze_csv_param.name
              type          = "DatasetReference"
              parameters = {
                folder = { value = "@item().source_folder", type = "Expression" }
                file   = { value = "@item().source_file", type = "Expression" }
              }
            }]
            outputs = [{
              referenceName = azurerm_data_factory_dataset_parquet.silver_parquet_param.name
              type          = "DatasetReference"
              parameters = {
                folder = { value = "@item().target_folder", type = "Expression" }
                file   = { value = "@concat(item().table, '.parquet')", type = "Expression" }
              }
            }]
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
          }
        ]
      }
    }
  ])
}