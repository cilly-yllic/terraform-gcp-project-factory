
# Terraform / Firebase Platform Architecture Specification

## Overview

Project Repository → Infrastructure Repository → Terraform Cloud → GCP/Firebase

目的:
開発者がプロジェクトリポジトリ上の設定ファイルを編集するだけで、
GCP Project作成からFirebase初期構築までを段階的に自動化できる基盤を構築する。

---

## 1. gcp-project-factory Repository

### Local Script Responsibility

Terraform実行前のbootstrap処理。

実施内容:

- infra-bootstrap Project作成
- terraform-project-factory Service Account作成
- terraform-project-factoryへの権限付与
- WIF/OIDC構成作成
- Terraform Cloud Dynamic Credentials準備

成果:

infra-bootstrap
└─ terraform-project-factory

---

## 2. terraform-gcp-project-factory

責務:

- GCP Project作成
- Billing Account紐付け
- terraform-{service}-{env} SA作成
- IAM設定
- Terraform Cloudからのimpersonation設定

例:

infra-bootstrap
├─ terraform-project-factory
├─ terraform-{service}-dev
├─ terraform-{service}-stg
└─ terraform-{service}-prd

作成対象:

- {service}-dev-001
- {service}-stg-001
- {service}-prd-001

---

## 3. terraform-google-firebase-project-platform

責務:

作成済みGCP ProjectをFirebase Platformとして初期化する。

対象:

- Firebase Project
- Authentication
- Firestore
- Storage
- Hosting
- App Hosting
- Secret Manager
- Cloud Tasks
- Cloud Scheduler
- PubSub
- Eventarc
- Data Connect

実行主体:

- terraform-{service}-dev
- terraform-{service}-stg
- terraform-{service}-prd

---

## Billing Account Strategy

Billing Accountはインフラ管理対象。

プロジェクトリポジトリはBilling Account IDを知らない。

利用するのは billing_account_key のみ。

例:

billing_account_key: {service}-main

Billing Account実体はinfra側管理。

---

## Project Repository

例:

service: {service}

environments:
  prd:
    project_id: {service}-prd-001
    billing_account_key: {service}-main

    firebase_platform:
      firebase: true
      firestore:
        location: asia-northeast1
      storage: true
      hosting: true
      secret_manager: true

  stg:
    project_id: {service}-stg-001
    billing_account_key: {service}-main

    firebase_platform:
      firebase: true
      firestore:
        location: asia-northeast1
      storage: true

  dev:
    project_id: {service}-dev-001
    billing_account_key: {service}-dev

    firebase_platform:
      firebase: true
      firestore:
        location: asia-northeast1
      storage: true
      hosting: true

開発者はこの設定のみ編集する。

---

## Initial Provisioning Flow

Developer
→ settings.yml変更
→ main merge
→ repository_dispatch
→ Infrastructure Repository
→ Workflow A

---

## Workflow A

project-factory実行

repository_dispatch
→ settings.yml取得
→ project-factory-{service} Workspace作成・更新
→ terraform-gcp-project-factory plan
→ terraform-gcp-project-factory apply (auto-apply)
→ Polling
→ Applied確認
→ Workflow B 起動 (workflow_call または workflow_dispatch)

責務:

- service ごとの project-factory-{service} Workspace 管理
- Project作成
- terraform-{service}-{env} SA 作成 (infra-bootstrap 配下)
- サービス Project IAM 設定
- Workspace 単位の直接 WIF binding 作成

---

## Workflow B

firebase-platform実行

Workflow A
→ workflow_call または workflow_dispatch
→ project-factory outputs取得
→ {service}-{env} Workspace作成・更新
→ firebase-project-platform plan
→ firebase-project-platform apply (env 別ポリシー)

責務:

- {service}-{env} Workspace 管理
- Firebase設定
- Firestore
- Hosting
- Storage
- Secret Manager
- その他Firebase機能
- 必要 API の自動有効化

---

## Polling Strategy

初期:

Terraform Cloud Run作成
→ GitHub Actions polling
→ Applied確認
→ 後続Workflow dispatch

将来:

Terraform Cloud Notification
→ Webhook
→ Workflow dispatch

---

## State Management

コード管理する識別子:

- project_id
- workspace_name
- terraform_service_account_id
- billing_account_key

コード管理しない値:

- project_number
- service_account_email
- workspace_id
- firebase_app_id

派生値はTerraform StateまたはAPIから取得する。

---

## Future Architecture

Project Repository
→ repository_dispatch
→ Infrastructure Repository
  → Workflow A (gcp-project-factory)
  → Workflow B (firebase-project-platform)
→ Terraform Cloud
→ GCP/Firebase

将来的にWebhook駆動へ移行可能。
