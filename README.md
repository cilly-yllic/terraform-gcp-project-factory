# terraform-gcp-project-factory

GCP Project 作成と Terraform 実行用 Service Account 作成・管理を行う Terraform Module。

Public Terraform Registry: `{namespace}/gcp-project-factory/google`

## 責務

- GCP Project 作成
- Billing Account 紐付け
- Project Labels 設定
- Terraform Service Account 作成 (`infra-bootstrap` Project 配下)
- Project レベル IAM 付与
- Workload Identity Federation 用 IAM 設定 (直接 WIF)

## 非対象

- Firebase / Firestore / Storage / Hosting 等
- `google_project_service` (API 有効化)
- Terraform Cloud Workspace 操作
- repository_dispatch / webhook

## 前提

以下が既に存在すること:

- `infra-bootstrap` Project
- `terraform-project-factory` Service Account
- Workload Identity Pool & Provider

## Usage

```hcl
module "project_factory" {
  source = "{namespace}/gcp-project-factory/google"

  project_id                   = "example-prd-001"
  project_name                 = "Example Production"
  org_id                       = "123456789012"
  billing_account_id           = "XXXXXX-XXXXXX-XXXXXX"
  terraform_service_account_id = "terraform-example-prd"
  tfc_workspace_name           = "example-prd"

  labels = {
    env     = "prd"
    service = "example"
  }
}
```

## Variables

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| `project_id` | GCP Project ID | `string` | — | yes |
| `project_name` | GCP Project display name | `string` | — | yes |
| `billing_account_id` | Billing Account ID | `string` | — | yes |
| `terraform_service_account_id` | Terraform SA ID (e.g. `terraform-example-prd`) | `string` | — | yes |
| `tfc_workspace_name` | TFC Workspace name for direct WIF impersonation | `string` | — | yes |
| `labels` | Labels to apply to the project | `map(string)` | `{}` | no |
| `bootstrap_project_id` | Bootstrap project ID where SA is created | `string` | `"infra-bootstrap"` | no |
| `workload_identity_pool_id` | Workload Identity Pool ID | `string` | `"terraform-cloud"` | no |
| `workload_identity_provider_id` | Workload Identity Provider ID | `string` | `"terraform-cloud"` | no |
| `org_id` | Numeric ID of the organization to create the project under. At least one of `org_id` or `folder_id` must be specified. | `string` | `null` | no* |
| `folder_id` | Numeric ID of the folder to create the project under. Takes precedence over `org_id`. At least one of `org_id` or `folder_id` must be specified. | `string` | `null` | no* |
| `deletion_policy` | The deletion policy for the project (PREVENT, ABANDON, or DELETE) | `string` | `"PREVENT"` | no |

## Outputs

| Name | Description |
|------|-------------|
| `project_id` | The project ID |
| `project_number` | The numeric identifier of the project |
| `terraform_service_account_id` | The Terraform service account ID |
| `terraform_service_account_email` | The Terraform service account email |
| `workload_identity_pool_id` | The Workload Identity Pool ID (pass-through for downstream modules) |
| `workload_identity_provider_id` | The Workload Identity Provider ID (pass-through for downstream modules) |
| `project_iam_members` | Map of IAM role to member binding for the Terraform SA |
| `wif_principal` | The Workload Identity Federation principal used for the SA binding |

## IAM

Project レベルで以下のロールが Terraform SA に付与される:

- `roles/resourcemanager.projectIamAdmin`
- `roles/serviceusage.serviceUsageAdmin`
- `roles/iam.serviceAccountAdmin`

WIF binding: `roles/iam.workloadIdentityUser` が `tfc_workspace_name` 制限つきで SA に付与される。

> **Note:** WIF principal は `attribute.terraform_workspace` を使用します。Bootstrap の Workload Identity Provider の attribute mapping がこの名前と一致している必要があります。一般的な TFC ドキュメントでは `attribute.terraform_workspace_name` が使われることがありますが、本モジュールは spec に従い `attribute.terraform_workspace` を使用しています。

## ディレクトリ構成

```
terraform-gcp-project-factory/
├── main.tf
├── variables.tf
├── outputs.tf
├── versions.tf
├── data.tf
├── README.md
├── examples/
│   ├── minimal/
│   └── complete/
└── modules/
    ├── project/
    ├── service-account/
    └── iam/
```
