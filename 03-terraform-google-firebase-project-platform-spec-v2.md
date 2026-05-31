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

### rtdb
null | true | object

### storage
null | true | object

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

## Console Access

### console_editors

Editor 権限。

### console_viewers

Viewer 権限。

---

## Service Accounts

追加 Service Account を作成可能。

---

## Outputs

- project_id
- enabled_apis
- firestore_default_database
- storage_default_bucket
- hosting_site_id
- app_hosting_name
- service_account_emails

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

Firebase Platform 構築責務だけに集中する。
