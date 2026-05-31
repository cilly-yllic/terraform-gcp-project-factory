# 02. terraform-gcp-project-factory specification

## 目的

公開 Terraform Registry Module として実装する。

この Module の責務は、GCP Project と Terraform 実行用 Service Account の作成および管理に限定する。

利用者はこの Module を使うことで、サービス用の GCP Project を作成し、その Project を管理するための Terraform Service Account を作成できる。

---

## Module 名

推奨:

```text
terraform-gcp-project-factory
```

Terraform Registry:

```text
{namespace}/gcp-project-factory/google
```

---

## 責務

この Module が扱う責務。

- GCP Project 作成
- Billing Account 紐付け
- Project Labels 設定
- Terraform Service Account 作成
- Terraform Service Account IAM 設定
- Workload Identity Federation 用 IAM 設定
- Project Outputs 提供

---

## 非対象

以下は扱わない。

- Firebase Project 化
- Firestore
- Storage
- Hosting
- App Hosting
- Secret Manager
- Cloud Tasks
- Terraform Cloud Workspace 作成
- Terraform Cloud Variables 設定
- Terraform Cloud Run 実行
- repository_dispatch
- webhook
- polling
- Billing Account 作成
- Billing Account 台帳管理

これらは別コンポーネントで扱う。

---

## 前提

以下が既に存在すること。

```text
infra-bootstrap Project
terraform-project-factory Service Account
Workload Identity Pool
Workload Identity Provider
```

作成元:

```text
01. infra-bootstrap
```

---

## 想定利用例

```hcl
module "project_factory" {
  source = "{namespace}/gcp-project-factory/google"

  project_id = "example-prd-001"
  project_name = "Example Production"

  billing_account_id = "XXXXXX-XXXXXX-XXXXXX"

  terraform_service_account_id = "terraform-example-prd"

  labels = {
    env     = "prd"
    service = "example"
  }
}
```

---

## 作成されるリソース

### Project

```text
example-prd-001
```

### Service Account

```text
terraform-example-prd
```

### Service Account Email

```text
terraform-example-prd@example-prd-001.iam.gserviceaccount.com
```

---

## 設計方針

### 冪等

Terraform の State によって管理する。

同じ入力で複数回 apply しても同じ結果になること。

### 決定的命名

Module が作成するリソース名は入力値から決定できること。

状態ファイル以外に管理台帳を持たない。

### 最小責務

Firebase 設定を扱わない。

Project 作成だけに集中する。

---

## Variables

### project_id

```hcl
project_id = string
```

必須。

例:

```text
example-prd-001
```

---

### project_name

```hcl
project_name = string
```

必須。

GCP Console 表示名。

---

### billing_account_id

```hcl
billing_account_id = string
```

必須。

Billing Account は事前作成済みとする。

---

### terraform_service_account_id

```hcl
terraform_service_account_id = string
```

必須。

例:

```text
terraform-example-prd
```

---

### labels

```hcl
labels = map(string)
```

任意。

例:

```hcl
labels = {
  service = "example"
  env     = "prd"
}
```

---

### API 有効化について

この Module は、サービス機能用 API を有効化しない。

例えば以下はこの Module の責務ではない。

```text
firebase.googleapis.com
firestore.googleapis.com
firebasehosting.googleapis.com
secretmanager.googleapis.com
cloudtasks.googleapis.com
```

これらは Project Repository 側の設定で有効化したい機能を指定し、`terraform-google-firebase-project-platform` Module が自動判定して有効化する。

例:

```yaml
firebase_platform:
  firestore: true
  hosting: true
  secret_manager: true
  cloud_tasks: true
```

この設定を元に `terraform-google-firebase-project-platform` が必要 API を有効化する。

したがって、この Module の責務は以下に限定する。

```text
GCP Project 作成
Billing Account 紐付け
Terraform Service Account 作成
IAM 付与
```

---

### bootstrap_project_id

```hcl
bootstrap_project_id = string
```

任意。

デフォルト:

```text
infra-bootstrap
```

---

### workload_identity_pool_id

```hcl
workload_identity_pool_id = string
```

任意。

デフォルト:

```text
terraform-cloud
```

---

### workload_identity_provider_id

```hcl
workload_identity_provider_id = string
```

任意。

デフォルト:

```text
terraform-cloud
```

---

## 作成リソース

### google_project

Project を作成する。

責務:

- Project 作成
- Billing Account 紐付け
- Labels 設定

---

### google_project_service

原則として実装しない。

Firebase / GCP サービス機能用 API は `terraform-google-firebase-project-platform` 側で有効化する。

この Module は Project 作成・Billing 紐付け・Terraform Service Account 作成・IAM 付与に集中する。

---

### google_service_account

terraform 用 Service Account を作成する。

例:

```text
terraform-example-prd
```

---

## IAM

### Project レベル

Terraform Service Account に以下を付与する。

初期案:

```text
roles/resourcemanager.projectIamAdmin
roles/serviceusage.serviceUsageAdmin
roles/iam.serviceAccountAdmin
```

---

### Impersonation

Workload Identity Federation を利用する。

対象:

```text
terraform-project-factory
```

が

```text
terraform-{service}-{env}
```

を impersonate できること。

付与ロール:

```text
roles/iam.serviceAccountTokenCreator
```

---

## Outputs

### project_id

```hcl
output "project_id"
```

---

### project_number

```hcl
output "project_number"
```

---

### terraform_service_account_id

```hcl
output "terraform_service_account_id"
```

---

### terraform_service_account_email

```hcl
output "terraform_service_account_email"
```

---

## ディレクトリ構成

```text
terraform-gcp-project-factory/
├── main.tf
├── variables.tf
├── outputs.tf
├── versions.tf
├── locals.tf
├── README.md
├── examples/
│   ├── minimal/
│   └── complete/
└── modules/
    ├── project/
    ├── service-account/
    ├── iam/
    └── api-enable/
```

---

## 完了条件

以下を満たすこと。

- Terraform Registry Module として公開可能
- Project 作成ができる
- Billing Account 紐付けができる
- Terraform Service Account が作成できる
- Outputs が取得できる
- Firebase を一切知らない
- Terraform Cloud を一切知らない
- repository_dispatch を一切知らない
- webhook を一切知らない

Project 作成責務だけに集中する。


---

## 修正方針: API 有効化責務の分離

Project Repository 側では、利用したい Firebase / GCP 機能を `terraform/settings.yml` などで指定する。

例:

```yaml
firebase_platform:
  firestore: true
  hosting: true
  secret_manager: true
  cloud_tasks: true
```

`infra-orchestrator` はこの設定を `terraform-google-firebase-project-platform` Workspace の Variables として同期する。

`terraform-google-firebase-project-platform` は、指定された機能から必要 API を自動判定して有効化する。

そのため、`terraform-gcp-project-factory` は `enabled_apis` を持たない。

責務は以下に限定する。

```text
Project
Billing
Terraform Service Account
IAM
```

この分離により、以下を避ける。

- Project Factory 側と Firebase Platform 側で API 設定が二重管理になる
- `firestore = true` なのに `firestore.googleapis.com` を Project Factory 側で追加し忘れる
- Project Factory が Firebase / GCP サービス機能の詳細を知りすぎる
