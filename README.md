# Azure Data Platform with Terraform

A small but production-minded Azure data platform, fully provisioned with Terraform. It builds an ADLS Gen2 data lake organized in a medallion layout, secures it with managed identities and least-privilege RBAC (no access keys anywhere), and runs an Azure Data Factory pipeline that converts raw CSV files into Parquet.

## Architecture

```mermaid
flowchart LR
    subgraph rg["rg-dataplatform-dev"]
        ADF["Azure Data Factory<br/>pl_bronze_to_silver"]
        subgraph lake["ADLS Gen2 (stdavidlakedev01)"]
            B["bronze<br/>raw CSV"]
            S["silver<br/>Parquet"]
            G["gold<br/>business-ready"]
        end
        KV["Key Vault<br/>(RBAC mode)"]
        UAMI["User-assigned identity<br/>id-dataplatform-dev"]
    end

    subgraph state["rg-tfstate"]
        TF["Storage account<br/>Terraform remote state"]
    end

    B -- "Copy activity<br/>CSV to Parquet" --> ADF
    ADF --> S
    S -.-> G
    ADF -. "system-assigned identity<br/>Storage Blob Data Contributor" .-> lake
    UAMI -. "Storage Blob Data Contributor" .-> lake
    UAMI -. "Key Vault Secrets User" .-> KV
```

## What gets deployed

| File | Resources | Purpose |
| --- | --- | --- |
| `main.tf` | Resource group, ADLS Gen2 account, `bronze` / `silver` / `gold` containers, subscription budget | Core storage with a medallion layout and cost alerts |
| `security.tf` | User-assigned managed identity, Key Vault, 4 role assignments | Identity-based access and secret management |
| `data_factory.tf` | Data Factory, linked service, 2 datasets, pipeline, 1 role assignment | Ingestion pipeline from bronze to silver |
| `variables.tf` | Variables and locals (tags, layers) | Same code for any environment |
| `outputs.tf` | Lake endpoint, Key Vault URI, identity client ID, ADF name | Values consumed by other tools |

## Security design

- **No shared keys.** `shared_access_key_enabled = false` on the lake. Every client (people, Data Factory, Terraform itself) authenticates with Microsoft Entra ID. A request with an account key fails with `KeyBasedAuthenticationNotPermitted`.
- **Managed identities, no passwords.** Data Factory connects to the lake with its system-assigned identity (`use_managed_identity = true`). A user-assigned identity is ready for services that need to share one identity.
- **Least privilege, scoped per resource.** Each role assignment targets a single resource, not the subscription:

  | Principal | Role | Scope |
  | --- | --- | --- |
  | Pipeline identity | Storage Blob Data Contributor | Data lake |
  | Pipeline identity | Key Vault Secrets User (read only) | Key Vault |
  | Data Factory | Storage Blob Data Contributor | Data lake |
  | Operator | Storage Blob Data Contributor | Data lake |
  | Operator | Key Vault Secrets Officer | Key Vault |

- **Control plane vs. data plane.** Subscription `Owner` can manage resources but cannot read data. Data access is granted explicitly with data-plane roles.
- **Safe migration order.** RBAC roles were assigned first, then shared keys were disabled after propagation, so no client lost access.
- **Secrets stay out of Terraform.** Key Vault is created by Terraform, but secrets are loaded with the Azure CLI so they never land in the state file.
- **Hardened storage.** TLS 1.2 minimum, no public blob access, HTTPS only.

## Remote state

State lives in a dedicated storage account (`rg-tfstate`), created once with the Azure CLI (bootstrap), because Terraform cannot store its state in a resource it manages itself.

- Blob versioning enabled, so previous state versions can be restored.
- State locking through blob leases, so two runs cannot change the infrastructure at the same time.
- Entra ID authentication (`use_azuread_auth = true`), no keys.

## Prerequisites

- Terraform >= 1.5
- Azure CLI
- An Azure subscription where you can create role assignments (Owner or User Access Administrator)

## Deploy

**1. Bootstrap the state storage (once):**

```powershell
$tfsa = "<unique-storage-name>"
az group create -n rg-tfstate -l eastus2
az storage account create -n $tfsa -g rg-tfstate -l eastus2 --sku Standard_LRS `
  --min-tls-version TLS1_2 --allow-blob-public-access false --allow-shared-key-access false
az storage account blob-service-properties update --account-name $tfsa -g rg-tfstate --enable-versioning true
az storage container-rm create --storage-account $tfsa -g rg-tfstate --name tfstate

$me = az ad signed-in-user show --query id -o tsv
$sa = az storage account show -n $tfsa -g rg-tfstate --query id -o tsv
az role assignment create --assignee-object-id $me --assignee-principal-type User `
  --role "Storage Blob Data Contributor" --scope $sa
```

Update `storage_account_name` in the `backend` block of `main.tf`.

**2. Set variables.** Create `terraform.tfvars` (git-ignored):

```hcl
alert_email = "you@example.com"
```

Storage account, Key Vault and Data Factory names must be globally unique. Change them in the code if needed.

**3. Deploy:**

```powershell
az login
$env:ARM_SUBSCRIPTION_ID = (az account show --query id -o tsv)
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

## Run the pipeline

```powershell
# Upload a sample file to bronze
az storage fs file upload --account-name stdavidlakedev01 -f bronze -s test.csv -p raw/test.csv --auth-mode login

# Trigger the pipeline
az datafactory pipeline create-run --factory-name adf-davidplat-dev01 -g rg-dataplatform-dev --name pl_bronze_to_silver

# Check the result
az storage fs file list --account-name stdavidlakedev01 -f silver --auth-mode login -o table
```

## Lessons learned

- **Missing row delimiter in a dataset.** The first pipeline run failed with `DelimitedTextInvalidSettings`. The ADF UI fills defaults that the API does not, so `row_delimiter` had to be set explicitly in code. Fixed in the dataset definition and redeployed.
- **Perpetual diff in pipeline JSON.** Azure added `compressionProperties = null` to the stored pipeline, so every plan showed a change. Fixed by declaring the same field in code instead of using `ignore_changes`, which would have hidden real changes.
- **Line endings.** CSV files created on Windows use CRLF and a BOM. Files are now written with LF, and `.gitattributes` enforces LF in the repo for Linux CI runners.

## Cost

A monthly budget alerts at 80% of actual spend and at 100% of forecasted spend. The platform itself costs cents per month while idle: storage, Key Vault and identities are nearly free, and Data Factory charges only per pipeline run.

## Roadmap

- [ ] GitHub Actions: `terraform plan` on every pull request, authenticated with OIDC federated credentials (no secrets)
- [ ] Metadata-driven ingestion (Lookup + ForEach) for many tables with one pipeline
- [ ] Reusable Terraform modules and a `prod` environment
- [ ] Databricks workspace using the user-assigned identity for silver-to-gold transformations
- [ ] Private endpoints and network restrictions on storage and Key Vault
