# 04. infra-orchestrator specification

## 目的

`infra-orchestrator` は、各 Project Repository の設定ファイル変更を起点に、Terraform Cloud / HCP Terraform の Workspace 作成・変数同期・Run 実行を自動化する非公開の運用基盤である。

このコンポーネントは Terraform Registry Module ではない。

`terraform-gcp-project-factory` と `terraform-google-firebase-project-platform` を利用し、Project 作成から Firebase Platform 初期構築までを段階的に実行する。

---

## 位置づけ

全体構成:

```text
Project Repository
  -> terraform/settings.yml
  -> repository_dispatch

infra-orchestrator
  -> settings.yml 取得
  -> billing_account_key 解決
  -> Terraform Cloud Workspace 作成/更新
  -> Terraform Cloud Variables 同期
  -> project-factory Run 実行
  -> polling
  -> firebase-platform Run 実行

Terraform Cloud / HCP Terraform
  -> terraform-gcp-project-factory
  -> terraform-google-firebase-project-platform

GCP / Firebase
```

---

## 責務

このコンポーネントの責務は以下。

- Project Repository から `terraform/settings.yml` を取得する
- 設定ファイルを検証する
- `billing_account_key` を infra 側の Billing Account Registry で解決する
- Terraform Cloud Project / Workspace を作成・更新する
- Terraform Cloud Variables を作成・更新する
- Terraform Cloud Environment Variables を作成・更新する
- `terraform-gcp-project-factory` の Run を起動する
- Run の完了を polling で待つ
- Run が applied になったら outputs を取得する
- 後続 Workflow を dispatch する
- `terraform-google-firebase-project-platform` の Run を起動する
- 必要に応じて plan / apply の承認ポリシーを分ける

---

## 非対象

以下は扱わない。

- GCP Project を直接作成する
- Firebase Resource を直接作成する
- Billing Account を作成する
- Service Account Key JSON を作成する
- Terraform Module の実装
- Terraform Provider の実装
- Webhook receiver の実装

初期実装では polling 方式を採用する。  
Terraform Cloud Notification / Webhook 方式は将来拡張とする。

---

## 前提

以下が作成済みであること。

```text
infra-bootstrap Project
terraform-project-factory Service Account
Workload Identity Pool
Workload Identity Provider
Terraform Cloud Organization
Terraform Cloud API Token
```

`infra-bootstrap` は 01 の bootstrap script で作成済みとする。

---

## Project Repository 側の設定

各 Project Repository は以下の設定ファイルを持つ。

```text
terraform/settings.yml
```

例:

```yaml
service: "{service}"

environments:
  dev:
    project_id: "{service}-dev-001"
    billing_account_key: "{service}-dev"

    firebase_platform:
      firebase: true
      firestore:
        location: "asia-northeast1"
      storage: true
      hosting: true

  stg:
    project_id: "{service}-stg-001"
    billing_account_key: "{service}-main"

    firebase_platform:
      firebase: true
      firestore:
        location: "asia-northeast1"
      storage: true

  prd:
    project_id: "{service}-prd-001"
    billing_account_key: "{service}-main"

    firebase_platform:
      firebase: true
      firestore:
        location: "asia-northeast1"
      storage: true
      hosting: true
```

Project Repository は Billing Account ID を知らない。  
`billing_account_key` のみを指定する。

---

## Infra Repository 側の Billing Account Registry

infra 側で Billing Account ID を管理する。

```text
configs/billing-accounts.yml
```

例:

```yaml
billing_accounts:
  "{service}-main":
    billing_account_id: "XXXXXX-XXXXXX-XXXXXX"
    description: "Main billing account for {service}"

  "{service}-dev":
    billing_account_id: "YYYYYY-YYYYYY-YYYYYY"
    description: "Development billing account for {service}"
```

`infra-orchestrator` は `settings.yml` の `billing_account_key` をこの registry で解決する。

---

## Workflow 構成

初期実装では Workflow を 2 つに分ける。

```text
Workflow A: project-factory-run
Workflow B: firebase-platform-run
```

---

## Workflow A: project-factory-run

### トリガー

Project Repository からの `repository_dispatch`。

event type 例:

```text
infra_project_factory_requested
```

payload 例:

```json
{
  "repository": "{owner}/{repository}",
  "ref": "main",
  "settings_path": "terraform/settings.yml",
  "service": "{service}",
  "environment": "prd"
}
```

`environment` が指定されない場合は、settings.yml 内の全 environment を対象にする。

---

### 処理

1. dispatch payload を検証する
2. 対象 Project Repository を checkout または GitHub API で参照する
3. `terraform/settings.yml` を取得する
4. settings schema を検証する
5. infra repo の `configs/billing-accounts.yml` を読み込む
6. `billing_account_key` を `billing_account_id` に解決する
7. Project Factory 用 Terraform Cloud Workspace を作成・更新する
8. Project Factory Workspace Variables を同期する
9. Project Factory Workspace Environment Variables を同期する
10. Terraform Cloud Run を起動する
11. Run status を polling する
12. `applied` になったら outputs を取得する
13. Workflow B を dispatch する

---

### Project Factory Workspace

Workspace 名:

```text
project-factory
```

または将来の分離を考慮して:

```text
project-factory-{scope}
```

初期実装では単一 Workspace でよい。

---

### Project Factory Variables

設定する Terraform Variables:

```text
bootstrap_project_id
parent
services
terraform_service_account_config
terraform_project_roles
workload_identity
```

`services` は Project Repository の `settings.yml` と Billing Account Registry を解決した結果から生成する。

例:

```json
{
  "{service}": {
    "environments": {
      "prd": {
        "project_id": "{service}-prd-001",
        "billing_account_id": "XXXXXX-XXXXXX-XXXXXX",
        "terraform_service_account_id": "terraform-{service}-prd"
      }
    }
  }
}
```

---

### Project Factory Environment Variables

Terraform Cloud Dynamic Credentials 用:

```text
TFC_GCP_PROVIDER_AUTH=true
TFC_GCP_RUN_SERVICE_ACCOUNT_EMAIL=terraform-project-factory@infra-bootstrap.iam.gserviceaccount.com
TFC_GCP_WORKLOAD_PROVIDER_NAME=projects/{project_number}/locations/global/workloadIdentityPools/{pool_id}/providers/{provider_id}
GOOGLE_PROJECT=infra-bootstrap
```

---

## Polling

初期実装では GitHub Actions 内で polling する。

### polling対象

Terraform Cloud Run。

### polling間隔

初期案:

```text
30 seconds
```

### timeout

初期案:

```text
30 minutes
```

### 成功状態

```text
applied
```

### 失敗状態

以下は失敗として扱う。

```text
errored
canceled
force_canceled
discarded
planned_and_finished
```

`planned_and_finished` は apply されていないため、初回作成フローでは成功扱いしない。

---

## Workflow B: firebase-platform-run

### トリガー

Workflow A からの `repository_dispatch`。

event type 例:

```text
firebase_platform_requested
```

payload 例:

```json
{
  "repository": "{owner}/{repository}",
  "ref": "main",
  "settings_path": "terraform/settings.yml",
  "service": "{service}",
  "environment": "prd",
  "project_factory_workspace": "project-factory"
}
```

---

### 処理

1. dispatch payload を検証する
2. Project Repository の `terraform/settings.yml` を取得する
3. Project Factory Workspace の outputs を取得する
4. 対象 service/env の `project_id` と `terraform_service_account_email` を取得する
5. Firebase Platform 用 Terraform Cloud Workspace を作成・更新する
6. Workspace Variables を同期する
7. Workspace Environment Variables を同期する
8. Terraform Cloud Run を起動する
9. 必要に応じて polling する

---

### Firebase Platform Workspace

Workspace 名:

```text
{service}-{env}
```

例:

```text
{service}-prd
```

特定サービス名は使わず、必ず `{service}` / `{env}` ベースの規則で決定する。

---

### Firebase Platform Variables

設定する Terraform Variables:

```text
project_id
region
firebase
authentication
firestore
rtdb
storage
hosting
app_hosting
data_connect
secret_manager
cloud_tasks
cloud_scheduler
pubsub
eventarc
console_editors
console_viewers
service_accounts
additional_apis
```

これらは Project Repository の `terraform/settings.yml` の `firebase_platform` セクションから生成する。

---

### Firebase Platform Environment Variables

Terraform Cloud Dynamic Credentials 用:

```text
TFC_GCP_PROVIDER_AUTH=true
TFC_GCP_RUN_SERVICE_ACCOUNT_EMAIL=terraform-{service}-{env}@infra-bootstrap.iam.gserviceaccount.com
TFC_GCP_WORKLOAD_PROVIDER_NAME=projects/{project_number}/locations/global/workloadIdentityPools/{pool_id}/providers/{provider_id}
GOOGLE_PROJECT={project_id}
```

SA email は payload を盲信せず、Project Factory outputs または決定的命名規則から取得する。

---

## 状態管理方針

### Gitで管理する値

Project Repository:

```text
service
environment
project_id
billing_account_key
firebase_platform settings
```

Infra Repository:

```text
billing_account_key
billing_account_id
Terraform Cloud organization/project settings
WIF provider information
```

### Gitで管理しない値

```text
project_number
workspace_id
run_id
service_account_email
firebase_app_id
```

これらは Terraform Cloud API / Terraform State / GCP API / 決定的命名規則から取得する。

---

## Workspace Upsert 方針

Workspace は名前で検索する。

存在する場合:

```text
update
```

存在しない場合:

```text
create
```

同じ Workspace を繰り返し作成しようとしない。

---

## Variable Upsert 方針

Workspace Variables は key で検索する。

存在する場合:

```text
update
```

存在しない場合:

```text
create
```

sensitive な値は Terraform Cloud 側で sensitive variable として扱う。

---

## Apply 方針

初期案:

```text
dev:
  auto apply allowed

stg:
  manual apply recommended

prd:
  manual apply required
```

ただし初期実装では、すべて plan までにして、apply は Terraform Cloud 側の承認に寄せてもよい。

---

## 将来の Webhook 移行

初期実装:

```text
Workflow A
  -> polling
  -> Workflow B dispatch
```

将来:

```text
Terraform Cloud Notification
  -> Webhook receiver
  -> Workflow B dispatch
```

Workflow B を dispatch ベースで分離しておくことで、polling 方式から webhook 方式へ移行しやすくする。

---

## 推奨ディレクトリ構成

```text
infra-orchestrator/
├── .github/
│   └── workflows/
│       ├── project-factory-run.yml
│       └── firebase-platform-run.yml
├── configs/
│   ├── billing-accounts.yml
│   └── terraform-cloud.yml
├── scripts/
│   ├── validate-settings.ts
│   ├── resolve-billing-account.ts
│   ├── sync-workspace.ts
│   ├── sync-variables.ts
│   ├── create-run.ts
│   ├── wait-run.ts
│   └── dispatch-next-workflow.ts
├── src/
│   ├── terraform-cloud/
│   ├── github/
│   ├── config/
│   └── workflows/
├── package.json
├── tsconfig.json
└── README.md
```

TypeScript 推奨。

理由:

- JSON/YAML の schema validation がしやすい
- Terraform Cloud API のリクエスト/レスポンス型を定義しやすい
- bash より保守性が高い
- workflow のロジックが大きくなるため

---

## Secrets

GitHub Actions Secrets:

```text
TFC_TOKEN
GITHUB_APP_ID
GITHUB_APP_PRIVATE_KEY
```

初期実装では GitHub App が重い場合、fine-grained PAT でもよい。

ただし将来的には GitHub App 推奨。

---

## セキュリティ方針

- Service Account Key JSON は使わない
- GCP への直接変更は GitHub Actions から行わない
- GCP 変更は Terraform Cloud + WIF 経由で行う
- Billing Account ID は infra repo 側で管理する
- Project repo には Billing Account ID を置かない
- Project repo には `billing_account_key` のみ置く
- dispatch payload を信用しすぎない
- 必ず対象 repo の `settings.yml` を読み直す
- Workflow B は Project Factory outputs を確認してから実行する

---

## 完了条件

- Project Repository の `terraform/settings.yml` 変更を契機に dispatch できる
- Workflow A が Project Factory Workspace を作成・更新できる
- Workflow A が Project Factory Run を起動できる
- Workflow A が Run completion を polling できる
- Workflow A が applied 後に Workflow B を dispatch できる
- Workflow B が Project Factory outputs を取得できる
- Workflow B が Firebase Platform Workspace を作成・更新できる
- Workflow B が Firebase Platform Variables を同期できる
- Workflow B が Firebase Platform Run を起動できる
- polling 方式から webhook 方式へ移行可能な構成になっている
