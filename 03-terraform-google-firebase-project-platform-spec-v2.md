# 03. terraform-google-firebase-project-platform specification

## 目的

公開 Terraform Registry Module として実装する。

この Module の責務は、既存の GCP Project を Firebase Platform として初期化し、Firebase および関連 GCP サービスを Terraform で管理可能にすることに限定する。

この Module は Project を作成しない。

Project は事前に作成済みであることを前提とする。

---

## Module 名

推奨:

terraform-google-firebase-project-platform

Terraform Registry:

{namespace}/firebase-project-platform/google

---

## 責務

- Firebase Project 化
- Firebase Authentication
- Firestore
- Realtime Database
- Storage
- Hosting
- App Hosting
- Data Connect
- Secret Manager
- Cloud Tasks
- Cloud Scheduler
- Pub/Sub
- Eventarc
- Firebase Extensions
- App Check
- Analytics
- Crashlytics
- Remote Config
- Performance Monitoring
- 必要 API の有効化
- Firebase/GCP 関連 IAM

---

## 非対象

- GCP Project 作成
- Billing Account 紐付け
- Billing Account 管理
- Terraform Cloud Workspace 作成
- Terraform Cloud Variables 設定
- Terraform Cloud Run 実行
- repository_dispatch
- webhook
- polling
- GitHub Actions
- Workload Identity Pool 作成
- Workload Identity Provider 作成
- terraform-project-factory 作成

---

## 前提

以下が既に存在すること。

- GCP Project
- Terraform Service Account
- Project IAM

作成元:

02. terraform-gcp-project-factory

---

## 設計方針

### Firebase Console の設定を Terraform 化する

可能な限り Firebase Console 上で変更できる設定を Terraform 管理対象にする。

### 機能単位で有効化する

利用者は機能単位で有効化する。

例:

firestore = true

### null / true / object パターン

無効:

firestore = null

デフォルト有効:

firestore = true

カスタム有効:

firestore = {
  location = "asia-northeast1"
}

---

## Variables

### project_id

必須。

対象 GCP Project。

### firebase
null | true | object

### authentication
null | true | object

### firestore
null | true | object

実装は `google_firestore_database` を使用 (詳細: 実装上の注意事項)。

### rtdb
null | true | object

### storage
null | true | object

デフォルト bucket は `{project}.firebasestorage.app` 形式。default IAM 不付与 (詳細: 実装上の注意事項)。

object 形式で以下を指定可能:

- `buckets`: 追加バケットのリスト (各バケットに `iams` 指定可能)
- `firestore_backup`: Firestore バックアップバケット (autoclass + 7 年 lifecycle + export IAM 自動設定)

### hosting
null | true | object

### app_hosting
null | true | object

### data_connect
null | true | object

### analytics
null | true | object

### app_check
null | true | object

### crashlytics
null | true | object

### remote_config
null | true | object

### performance
null | true | object

### extensions
null | true | object

### secret_manager
null | true | object

### cloud_tasks
null | true | object

### cloud_scheduler
null | true | object

### pubsub
null | true | object

### eventarc
null | true | object

### users
list(object) | []

詳細は「Users」セクション参照。

### service_accounts
list(object) | []

詳細は「Service Accounts」セクション参照。

---

## API 自動判定

利用者は API を意識しない。

Module が機能から必要 API を自動判定する。

例:

hosting = true

↓

firebasehosting.googleapis.com

data_connect = true

↓

firebasedataconnect.googleapis.com
sqladmin.googleapis.com

---

## additional_apis

自動判定外の API を追加できる。

---

## Users

### users

list(object)

Project IAM メンバー。

- `email`: ユーザーメールアドレス (必須)
- `role`: `viewer` | `editor` | `owner` (デフォルト: `viewer`)
- `deploy`: `true` にすると Cloud Functions / Artifact Registry デプロイ権限を自動付与 (デフォルト: `false`)

旧来の `console_editors` / `console_viewers` 分離は廃止し、`users` に統合。role は member の属性として持たせ、`deploy` フラグでデプロイ用権限の自動付与も一元管理する。

---

## Service Accounts

追加 Service Account を作成可能。

### `type = "deploy"` パターン

`args` フラグで必要な IAM ロールを自動付与する:

| args | 自動付与 role |
|---|---|
| `hosting` | `roles/firebasehosting.admin` |
| `functions` | `roles/cloudfunctions.admin`, `roles/iam.serviceAccountUser`, `roles/artifactregistry.admin` |
| `firestore` | `roles/datastore.indexAdmin`, `roles/firebaserules.admin` |
| `storage` | `roles/firebasestorage.viewer`, `roles/storage.objectAdmin`, `roles/storage.admin` |
| `scheduler` | `roles/cloudscheduler.admin` |
| `tasks` | `roles/cloudtasks.queueAdmin` |
| `blocking` | `roles/firebaseauth.admin` |

追加で `roles` に任意のカスタムロールを指定可能。

---

## Outputs

- project_id
- enabled_apis
- firestore_default_database
- storage_default_bucket
- hosting_site_id
- app_hosting_name
- service_account_emails
- user_members
- user_roles
- service_account_roles

---

## 実装上の注意事項

### Firestore 初期化方法

`google_firestore_database` リソースを使用する。Firestore 初期化に `google_app_engine_application` を使う旧来のパターンは採用しない。

理由:

- `google_app_engine_application` は副作用として GAE アプリケーションを作成してしまう
- `google_firestore_database` は Firestore DB を直接作成でき、複数 DB 構成にも対応する
- Google 公式も `google_firestore_database` を推奨

### Storage デフォルトバケット名

新規 Firebase Project では `{project}.firebasestorage.app` 形式が default。

旧来の `{project}.appspot.com` 形式は legacy project にのみ残存する場合がある。本 Module は新規 project を前提に `{project}.firebasestorage.app` を default bucket として扱う。

### Storage バケットの default IAM

デフォルトでは IAM を一切付与しない。`allUsers` への `roles/storage.legacyObjectReader` 等の public read を default では付与しない方針とする。

public read が必要な場合は `storage` variable の object 形式で明示的に `iams` を指定する。

理由:

- セキュリティ観点から「明示指定」が推奨パターン
- 意図しない public 公開を防止

例:

```hcl
storage = {
  iams = [
    {
      role    = "roles/storage.legacyObjectReader"
      members = ["allUsers"]
    }
  ]
}
```

---

## Known Limitations

| Item | Description |
|---|---|
| Default bucket format | New Firebase projects use `{project}.firebasestorage.app`. Legacy projects may still use `{project}.appspot.com`. |
| Firestore initialization | `google_app_engine_application` is deprecated for Firestore setup. Use `google_firestore_database` for new projects. |

---

## ディレクトリ構成

terraform-google-firebase-project-platform/
├── main.tf
├── variables.tf
├── outputs.tf
├── versions.tf
├── locals.tf
├── README.md
├── examples/
└── modules/
    ├── firebase/
    ├── auth/
    ├── firestore/
    ├── rtdb/
    ├── storage/
    ├── hosting/
    ├── app-hosting/
    ├── data-connect/
    ├── analytics/
    ├── app-check/
    ├── crashlytics/
    ├── remote-config/
    ├── performance/
    ├── extensions/
    ├── secret-manager/
    ├── cloud-tasks/
    ├── cloud-scheduler/
    ├── pubsub/
    ├── eventarc/
    └── iam/

---

## 完了条件

- Terraform Registry Module として公開可能
- Firebase Project 化ができる
- Firestore 作成ができる
- Storage 作成ができる
- Hosting 作成ができる
- App Hosting 作成ができる
- Data Connect 作成ができる
- Secret Manager 作成ができる
- API 自動判定ができる
- Outputs が取得できる
- GCP Project を作成しない
- Billing を知らない
- Terraform Cloud を知らない
- repository_dispatch を知らない
- webhook を知らない
- Firestore 初期化に `google_firestore_database` を使用する (`google_app_engine_application` 不使用)
- Storage default bucket は `{project}.firebasestorage.app` 形式で扱う
- Storage デフォルトでは public IAM を付与しない (明示指定のみ)

Firebase Platform 構築責務だけに集中する。
