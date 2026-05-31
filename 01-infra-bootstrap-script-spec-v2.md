# 01. infra-bootstrap script specification

## 目的

`terraform-gcp-project-factory` リポジトリ内に、Terraform Cloud / HCP Terraform から GCP を操作するための最初の bootstrap script を実装する。

この工程の目的は、Terraform Cloud が `terraform-project-factory` Service Account を Workload Identity Federation / OIDC 経由で impersonate できる状態を作ること。

この工程では Terraform HCL は使わず、`Makefile` + `bash` を使う。

理由:

- `infra-bootstrap` Project 自体は Terraform 実行前に存在している必要がある
- 最初の `terraform-project-factory` Service Account は、人間の管理者権限で作る必要がある
- Workload Identity Federation の起点も、最初だけ手動または script で作る必要がある
- この処理は頻繁に変更しないため、Terraform module 化よりも明示的な script の方が分かりやすい

---

## この工程の責務

この工程で扱う責務は以下に限定する。

- `infra-bootstrap` GCP Project 作成
- `infra-bootstrap` GCP Project への Billing Account 紐付け
- `infra-bootstrap` GCP Project で必要な最低限の API 有効化
- `terraform-project-factory` Service Account 作成
- `terraform-project-factory` Service Account への初期 IAM 付与
- Workload Identity Pool 作成
- Workload Identity Pool Provider 作成
- Terraform Cloud / HCP Terraform から `terraform-project-factory` を impersonate するための IAM binding 作成
- Terraform Cloud Workspace に設定すべき Dynamic Credentials 用の値を出力

---

## この工程の非対象

以下はこの bootstrap script では扱わない。

- サービス用 GCP Project 作成
- `{service}-{env}-{num}` Project 作成
- `terraform-{service}-{env}` Service Account 作成
- サービス用 Project への IAM 付与
- Firebase Project 化
- Firestore / Storage / Hosting / App Hosting / Secret Manager / Cloud Tasks 等の作成
- Firebase / GCP サービス機能用 API の有効化
- Terraform Cloud Project 作成
- Terraform Cloud Workspace 作成
- Terraform Cloud Workspace Variables / Environment Variables 設定
- Terraform Cloud Run 起動
- repository_dispatch / webhook / polling
- Billing Account 台帳管理

---

## 後続工程との関係

```text
01. infra-bootstrap script
  -> infra-bootstrap Project
  -> terraform-project-factory SA
  -> WIF / OIDC

02. terraform-gcp-project-factory module
  -> service/env GCP Project
  -> terraform-{service}-{env} SA
  -> target Project IAM
  -> impersonation IAM

03. terraform-google-firebase-project-platform module
  -> Firebase Project 化
  -> Firebase / GCP 周辺サービス設定

04. infra-orchestrator
  -> Project repository settings.yml 読み取り
  -> Terraform Cloud Workspace 作成/更新
  -> Variables 同期
  -> Run 起動
  -> polling
  -> 後続 workflow dispatch
```

---

## 実装方針

### 採用構成

```text
terraform-gcp-project-factory/
├── Makefile
├── docs/
│   └── bootstrap.md
├── scripts/
│   ├── bootstrap.sh
│   └── bootstrap.example.env
└── .gitignore
```

### Makefile の役割

`Makefile` は利用者向けの入口に限定する。

```bash
make bootstrap-check
make bootstrap
make bootstrap-print-env
```

複雑な処理は `scripts/bootstrap.sh` に委譲する。

### bash の役割

`scripts/bootstrap.sh` は実処理を担当する。

- 入力値検証
- gcloud コマンド実行
- 既存リソース確認
- 作成処理
- IAM binding
- Terraform Cloud に設定すべき値の出力

---

## bootstrap.example.env

以下のファイルを作成する。

```text
scripts/bootstrap.example.env
```

内容:

```bash
# Bootstrap project
BOOTSTRAP_PROJECT_ID="infra-bootstrap"
BOOTSTRAP_PROJECT_NAME="infra-bootstrap"

# Billing account for infra-bootstrap itself.
# Billing Account itself is managed outside this script.
BILLING_ACCOUNT_ID="XXXXXX-XXXXXX-XXXXXX"

# Use either ORGANIZATION_ID or FOLDER_ID.
ORGANIZATION_ID=""
FOLDER_ID=""

REGION="asia-northeast1"

# Terraform Project Factory Service Account
TERRAFORM_PROJECT_FACTORY_SA_ID="terraform-project-factory"
TERRAFORM_PROJECT_FACTORY_SA_DISPLAY_NAME="Terraform Project Factory"

# Workload Identity Federation
WORKLOAD_IDENTITY_POOL_ID="terraform-cloud"
WORKLOAD_IDENTITY_POOL_DISPLAY_NAME="Terraform Cloud"

WORKLOAD_IDENTITY_PROVIDER_ID="terraform-cloud"
WORKLOAD_IDENTITY_PROVIDER_DISPLAY_NAME="Terraform Cloud"

# Terraform Cloud / HCP Terraform
# Used only for restricting OIDC access by Terraform Cloud organization.
TFC_ORGANIZATION_NAME="example-terraform-cloud-org"

# Behavior
CONFIRM_BEFORE_APPLY="true"
```

---

## 不要にした設定

以下は bootstrap script の責務から外す。

```bash
TFC_PROJECT_NAME
TFC_PROJECT_FACTORY_WORKSPACE_NAME
TFC_OIDC_ISSUER_URI
TFC_OIDC_ALLOWED_AUDIENCE
DRY_RUN
```

理由:

- `TFC_PROJECT_NAME`: Terraform Cloud Project は infra-orchestrator 側で管理する
- `TFC_PROJECT_FACTORY_WORKSPACE_NAME`: Workspace は infra-orchestrator 側で管理する
- `TFC_OIDC_ISSUER_URI`: Terraform Cloud 前提なら `https://app.terraform.io` で固定
- `TFC_OIDC_ALLOWED_AUDIENCE`: Terraform Cloud 前提なら `https://app.terraform.io` で固定
- `DRY_RUN`: 初期実装では不要。必要になった場合に後から追加する

---

## .gitignore

以下を追加する。

```gitignore
/.env
```

---

## Makefile 要件

```makefile
.PHONY: bootstrap bootstrap-check bootstrap-print-env

bootstrap:
	bash scripts/bootstrap.sh apply

bootstrap-check:
	bash scripts/bootstrap.sh check

bootstrap-print-env:
	bash scripts/bootstrap.sh print-env
```

---

## scripts/bootstrap.sh 要件

### 基本方針

- `set -euo pipefail` を使う
- `main` 関数を用意する
- 処理を関数分割する
- `apply`, `check`, `print-env` の subcommand を受け付ける
- `/.env` を読み込む
- `/.env` がない場合は明確なエラーを出す
- 既存リソースがある場合は再作成せず skip する
- 可能な限り冪等にする
- Service Account Key JSON は作成しない

---

## subcommand

### check

```bash
bash scripts/bootstrap.sh check
```

実施内容:

- 必要コマンド確認
- gcloud login 状態確認
- 必須環境変数確認
- `ORGANIZATION_ID` / `FOLDER_ID` の指定ルール確認
- Billing Account 存在確認
- `infra-bootstrap` Project 存在確認
- `terraform-project-factory` Service Account 存在確認
- Workload Identity Pool 存在確認
- Workload Identity Provider 存在確認

`check` は作成処理を行わない。

### apply

```bash
bash scripts/bootstrap.sh apply
```

実施内容:

1. 入力値検証
2. `infra-bootstrap` Project 作成
3. Billing Account 紐付け
4. 必要 API 有効化
5. `terraform-project-factory` Service Account 作成
6. `terraform-project-factory` への IAM 付与
7. Workload Identity Pool 作成
8. Workload Identity Provider 作成
9. Terraform Cloud Organization から `terraform-project-factory` を impersonate できるように IAM binding 作成
10. Terraform Cloud に設定すべき値を出力

### print-env

```bash
bash scripts/bootstrap.sh print-env
```

Terraform Cloud Workspace に設定する値を出力する。

出力例:

```text
TFC_GCP_PROVIDER_AUTH=true
TFC_GCP_RUN_SERVICE_ACCOUNT_EMAIL=terraform-project-factory@infra-bootstrap.iam.gserviceaccount.com
TFC_GCP_WORKLOAD_PROVIDER_NAME=projects/{project_number}/locations/global/workloadIdentityPools/{pool_id}/providers/{provider_id}
GOOGLE_PROJECT=infra-bootstrap
```

---

## 必須環境変数

```text
BOOTSTRAP_PROJECT_ID
BOOTSTRAP_PROJECT_NAME
BILLING_ACCOUNT_ID
TERRAFORM_PROJECT_FACTORY_SA_ID
WORKLOAD_IDENTITY_POOL_ID
WORKLOAD_IDENTITY_PROVIDER_ID
TFC_ORGANIZATION_NAME
```

`ORGANIZATION_ID` または `FOLDER_ID` のどちらか一方を必須にする。

両方指定された場合はエラーにする。

---

## 固定値として扱うもの

Terraform Cloud / HCP Terraform を前提にするため、以下は script 内部の固定値として扱う。

```bash
TFC_OIDC_ISSUER_URI="https://app.terraform.io"
TFC_OIDC_ALLOWED_AUDIENCE="https://app.terraform.io"
```

必要になった場合のみ、将来変数化する。

---

## 有効化する API

`infra-bootstrap` Project で以下を有効化する。

```text
cloudresourcemanager.googleapis.com
serviceusage.googleapis.com
iam.googleapis.com
iamcredentials.googleapis.com
sts.googleapis.com
cloudbilling.googleapis.com
```

これは bootstrap Project 用の API である。

サービス用 Project の API はここでは有効化しない。

---

## Project 作成

`BOOTSTRAP_PROJECT_ID` の Project が存在するか確認する。

存在する場合は skip。

存在しない場合は以下で作成する。

### Folder 配下

```bash
gcloud projects create "${BOOTSTRAP_PROJECT_ID}" \
  --name="${BOOTSTRAP_PROJECT_NAME}" \
  --folder="${FOLDER_ID}"
```

### Organization 配下

```bash
gcloud projects create "${BOOTSTRAP_PROJECT_ID}" \
  --name="${BOOTSTRAP_PROJECT_NAME}" \
  --organization="${ORGANIZATION_ID}"
```

---

## Billing Account 紐付け

`infra-bootstrap` Project に Billing Account を紐付ける。

```bash
gcloud billing projects link "${BOOTSTRAP_PROJECT_ID}" \
  --billing-account="${BILLING_ACCOUNT_ID}"
```

既に紐付いている場合は skip。

Billing Account 自体の作成・台帳管理は行わない。

---

## terraform-project-factory Service Account 作成

作成先:

```text
infra-bootstrap
```

Service Account ID:

```text
terraform-project-factory
```

メールアドレス:

```text
terraform-project-factory@{infra-bootstrap}.iam.gserviceaccount.com
```

既に存在する場合は skip。

---

## IAM 付与

`terraform-project-factory` は後続の `terraform-gcp-project-factory` module を実行するための親 Service Account。

初期案として以下を付与する。

### Organization または Folder

```text
roles/resourcemanager.projectCreator
roles/resourcemanager.projectIamAdmin
roles/iam.serviceAccountAdmin
roles/serviceusage.serviceUsageAdmin
```

### Billing Account

```text
roles/billing.user
```

### infra-bootstrap Project

```text
roles/iam.serviceAccountAdmin
roles/iam.serviceAccountTokenCreator
roles/serviceusage.serviceUsageAdmin
roles/iam.workloadIdentityPoolAdmin
```

実装時には role 付与箇所を明確に分けること。

---

## Workload Identity Pool 作成

作成先:

```text
infra-bootstrap
```

Pool ID:

```text
terraform-cloud
```

既に存在する場合は skip。

---

## Workload Identity Provider 作成

Provider ID:

```text
terraform-cloud
```

Issuer:

```text
https://app.terraform.io
```

Allowed Audience:

```text
https://app.terraform.io
```

Attribute Mapping:

```text
google.subject=assertion.sub
attribute.terraform_organization=assertion.terraform_organization_name
attribute.terraform_project=assertion.terraform_project_name
attribute.terraform_workspace=assertion.terraform_workspace_name
attribute.terraform_run_phase=assertion.terraform_run_phase
```

Attribute Condition:

```text
assertion.terraform_organization_name == "{TFC_ORGANIZATION_NAME}"
```

この段階では Workspace 単位では制限しない。

理由:

- Workspace 作成は infra-orchestrator の責務
- bootstrap 時点では Workspace の存在を前提にしない
- 後続の Service Account impersonation 側で Workspace 単位の制御を追加できる

---

## Service Account impersonation 許可

Terraform Cloud Organization から `terraform-project-factory` を impersonate できるようにする。

付与ロール:

```text
roles/iam.workloadIdentityUser
```

対象:

```text
terraform-project-factory@{infra-bootstrap}.iam.gserviceaccount.com
```

principalSet は `TFC_ORGANIZATION_NAME` に対応する attribute を使う。

Workspace 単位制限はこの bootstrap script では扱わない。

---

## セキュリティ方針

- Service Account Key JSON は作成しない
- credentials ファイルは出力しない
- `/.env` は Git 管理しない
- Terraform Cloud には WIF / OIDC 用の設定値のみ渡す
- bootstrap script は Terraform Cloud Project / Workspace を操作しない
- bootstrap script はサービス用 Project を作成しない
- Workspace 単位の厳密な制御は後続工程で扱う

---

## docs/bootstrap.md 要件

`docs/bootstrap.md` に以下を記載する。

### 概要

この bootstrap script は、Terraform Cloud / HCP Terraform が `terraform-project-factory` Service Account を WIF/OIDC 経由で impersonate できる状態を作るためのもの。

### 実行手順

```bash
cp scripts/bootstrap.example.env /.env
vi /.env

make bootstrap-check
make bootstrap
make bootstrap-print-env
```

### Terraform Cloud への設定

`make bootstrap-print-env` の出力を、後続の Project Factory Workspace に設定する。

### 非対象範囲

- Project Factory HCL
- Firebase Platform HCL
- Workspace orchestration
- Billing Account registry

### トラブルシューティング

最低限以下を記載する。

- Billing Account 権限不足
- Project 作成権限不足
- API 有効化失敗
- Service Account 作成失敗
- Workload Identity Pool 作成失敗
- Workload Identity Provider 作成失敗
- Terraform Cloud から impersonation できない
- Attribute Condition 不一致

---

## 完了条件

以下を満たすこと。

- `Makefile` がある
- `scripts/bootstrap.sh` がある
- `scripts/bootstrap.example.env` がある
- `docs/bootstrap.md` がある
- `/.env` が `.gitignore` に含まれている
- `make bootstrap-check` が実行できる
- `make bootstrap` が実行できる
- `make bootstrap-print-env` が実行できる
- `infra-bootstrap` Project が作成される
- `terraform-project-factory` Service Account が作成される
- Workload Identity Pool が作成される
- Workload Identity Provider が作成される
- Terraform Cloud Organization から `terraform-project-factory` を impersonate できる
- Service Account Key JSON を一切作成していない
