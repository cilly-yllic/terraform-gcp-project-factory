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

## Repository 構成方針

本 repository は 2 つの要素を同居させる:

- **Module 本体** (`main.tf`, `variables.tf`, `outputs.tf`, `modules/` 等): 公開 Terraform Registry Module
- **Bootstrap reference implementation** (`Makefile`, `scripts/`, `docs/bootstrap.md`): `infra-bootstrap` Project / `terraform-project-factory` SA / WIF Pool & Provider を立ち上げる Makefile + bash スクリプト (詳細は spec 01)

bootstrap script はモジュール利用前の前提条件を構築するための reference であり、利用者は自組織で改変・流用してよい。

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

  project_id   = "example-prd-001"
  project_name = "Example Production"

  billing_account_id           = "XXXXXX-XXXXXX-XXXXXX"
  terraform_service_account_id = "terraform-example-prd"

  # この SA を直接 WIF で impersonate する TFC Workspace 名
  tfc_workspace_name = "example-prd"

  labels = {
    env     = "prd"
    service = "example"
  }
}
```

`terraform_service_account_id` の SA は `infra-bootstrap` Project 配下に作成され、`tfc_workspace_name` で指定した Terraform Cloud Workspace から直接 WIF で impersonate される。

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
terraform-example-prd@infra-bootstrap.iam.gserviceaccount.com
```

Service Account 自体は `infra-bootstrap` Project 配下に作成する。

理由:

- サービス Project の API 有効化に依存せず SA を準備できる
- 全 Terraform SA を 1 か所に集約することで管理が単純化される
- サービス Project は admin SA を持たない素の状態に保てる
- `terraform-project-factory` の `iam.serviceAccountAdmin` 権限を `infra-bootstrap` Project 内に限定できる (Org/Folder 全体に与える必要がない)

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

### tfc_workspace_name

```hcl
tfc_workspace_name = string
```

必須。

`terraform-{service}-{env}` を直接 WIF で impersonate する Terraform Cloud Workspace 名。

例:

```text
{service}-prd
```

この値は principalSet attribute `terraform_workspace` の値として binding に埋め込まれ、当該 Workspace 以外からは impersonation 不可となる。

組織レベル binding は `terraform-project-factory` (bootstrap で作成) のみに適用する。`terraform-{service}-{env}` 側は Workspace 単位の最小権限とする。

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

`terraform-{service}-{env}` に対し、サービス Project レベルで以下を付与する。

初期案:

```text
roles/resourcemanager.projectIamAdmin
roles/serviceusage.serviceUsageAdmin
roles/iam.serviceAccountAdmin
```

これらは本 Module が最低限付与する base ロール。

Firebase 系の詳細ロール (`roles/firebase.admin`, `roles/datastore.owner`, `roles/storage.admin`, `roles/firebasehosting.admin`, `roles/secretmanager.admin` 等) は `terraform-google-firebase-project-platform` 側が `projectIamAdmin` 経由で self-grant する。

本 Module は Firebase 機能の詳細を知らないため、Firebase 固有ロールはここでは付与しない。

---

### Impersonation

Terraform Cloud Workspace `{tfc_workspace_name}` から `terraform-{service}-{env}` を **直接 WIF** で impersonate できるようにする。

二段 impersonation (`serviceAccountTokenCreator` 経由) は使わない。

付与ロール:

```text
roles/iam.workloadIdentityUser
```

対象 SA:

```text
terraform-{service}-{env}@{bootstrap_project_id}.iam.gserviceaccount.com
```

principal:

```text
principalSet://iam.googleapis.com/projects/{bootstrap_project_number}/locations/global/workloadIdentityPools/{workload_identity_pool_id}/attribute.terraform_workspace/{tfc_workspace_name}
```

`bootstrap_project_number` は `data "google_project"` で `bootstrap_project_id` から解決する。

bootstrap script で作成済みの WIF Pool / Provider はそのまま再利用し、本 Module は SA 単位の `workloadIdentityUser` binding のみを追加する。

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

`Makefile` / `scripts/` / `docs/bootstrap.md` は spec 01 で定義する bootstrap reference implementation。Module 本体は root の `*.tf` 群と `modules/` 配下。

`modules/api-enable/` は持たない。API 有効化は `terraform-google-firebase-project-platform` 側の責務。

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
