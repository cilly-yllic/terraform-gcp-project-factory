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

これらは [bootstrap script](docs/bootstrap.md) で作成できます。詳細は [spec 01 (infra-bootstrap)](01-infra-bootstrap-script-spec-v2.md) を参照してください。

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

## Examples

- [minimal](examples/minimal/) — 必須 input のみのシンプルな例
- [complete](examples/complete/) — 全 input 指定 + labels / WIF / folder 設定済みの完全な例

<!-- BEGIN_TF_DOCS -->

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

<!-- END_TF_DOCS -->

## IAM

Project レベルで以下のロールが Terraform SA に付与される:

- `roles/resourcemanager.projectIamAdmin`
- `roles/serviceusage.serviceUsageAdmin`
- `roles/iam.serviceAccountAdmin`

WIF binding: `roles/iam.workloadIdentityUser` が `tfc_workspace_name` 制限つきで SA に付与される。

> **Note:** WIF principal は `attribute.terraform_workspace` を使用します。Bootstrap の Workload Identity Provider の attribute mapping がこの名前と一致している必要があります。一般的な TFC ドキュメントでは `attribute.terraform_workspace_name` が使われることがありますが、本モジュールは spec に従い `attribute.terraform_workspace` を使用しています。

## 制約事項

- `org_id` と `folder_id` のいずれか一方は必ず指定する必要があります。`folder_id` を指定した場合、`org_id` は無視されます。
- Service Account は `bootstrap_project_id` (デフォルト `infra-bootstrap`) 配下に作成されます。サービス Project 配下ではありません。
- API 有効化 (`google_project_service`) はこの Module では行いません。Firebase / GCP サービス機能の API 有効化は [`terraform-google-firebase-project-platform`](https://github.com/MoooDoNE/terraform-google-firebase-project-platform) 側で行います。
- Terraform Cloud Workspace の作成・変数設定はこの Module では行いません。

## Bootstrap

本モジュールの前提となる `infra-bootstrap` Project / Service Account / WIF を構築するための bootstrap script を同梱しています。

```bash
# 環境変数ファイルを準備
cp scripts/bootstrap.example.env .env
vi .env

# 事前確認
make bootstrap-check

# リソース作成
make bootstrap
```

詳細は [docs/bootstrap.md](docs/bootstrap.md) を参照してください。

## 関連リポジトリ

| Repository | Description |
|------------|-------------|
| [terraform-google-firebase-project-platform](https://github.com/MoooDoNE/terraform-google-firebase-project-platform) | Firebase / GCP サービス機能の有効化・設定を行う downstream Module |
| [terraform-gcp-project-factory (spec 01)](01-infra-bootstrap-script-spec-v2.md) | infra-bootstrap 構築スクリプトの仕様 |

## ディレクトリ構成

```
terraform-gcp-project-factory/
├── main.tf
├── variables.tf
├── outputs.tf
├── versions.tf
├── data.tf
├── locals.tf
├── README.md
├── LICENSE
├── Makefile                      # bootstrap reference impl (spec 01)
├── scripts/                      # bootstrap reference impl (spec 01)
│   ├── bootstrap.sh
│   └── bootstrap.example.env
├── docs/
│   └── bootstrap.md              # bootstrap reference impl (spec 01)
├── examples/
│   ├── minimal/
│   └── complete/
└── modules/
    ├── project/
    ├── service-account/
    └── iam/
```

## License

[Apache 2.0](LICENSE)
