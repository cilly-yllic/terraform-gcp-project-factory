# 05. Phase 2 webhook-driven architecture & Cloud Run router specification

## 目的

Phase 1 (spec 04) の polling 方式を webhook 駆動に置き換え、Terraform Cloud Run の完了通知から直接後続 Workflow を発火する。

これにより以下を実現する:

- polling 待ちの削減によるレイテンシ短縮
- GitHub Actions の polling 実行時間 (= 課金) の削減
- 中央集約 orchestrator (Phase 1 の infra-orchestrator) への依存削減

---

## 位置づけ

- 本仕様は Phase 1 (`infra-orchestrator`, polling) と **共存可能** に設計する
- Project Repository 側の workflow を **opt-in** で webhook 方式に切り替えられる
- 既存の `infra-orchestrator` を完全に置換することは強制しない
- Cloud Run router を未デプロイの状態でも Phase 1 にフォールバック可能

---

## 全体フロー

```text
Project Repository (settings.yml merge to env branch)
  ↓ Project Repo の Workflow (Action A 使用; spec 06)
  ↓
Terraform Cloud (project-factory-{service} Workspace, Run for 1 env)
  ↓ applied
  ↓ TFC Notification (webhook)
  ↓
Cloud Run router (terraform-google-firebase-project-platform repo の reference impl)
  ↓ HMAC verify → routing
  ↓
GitHub repository_dispatch → Project Repository
  ↓ Project Repo の Workflow (Action B 使用; spec 06)
  ↓
Terraform Cloud ({service}-{env} Workspace, Firebase Platform Run)
  ↓ applied → terminal
Firebase Project 完成
```

---

## Workspace 構造 (Phase 1 と同一)

- `project-factory-{service}`: per-service。state は当該 service の provisioning 済 env を累積
- `{service}-{env}`: per env。Firebase Platform 専用 (terminal)

Phase 2 で Workspace 構造は変えない。違いは「Run 完了の検知方法」のみ (polling → webhook)。

---

## Terraform Cloud Notification 設定

各 `project-factory-{service}` Workspace に対し下記を設定する:

- **destination URL**: Cloud Run router の HTTPS endpoint
- **triggers**: run completion events (`applied`, `errored`, `canceled`, `planned_and_finished` 等)
- **HMAC token**: notification 作成時に発行する共有 secret (Cloud Run と一致させる)
- **payload version**: `1` (現行 TFC API バージョン)

Workspace 作成時の作業は Action A or Workspace upsert ロジックの一部として自動化する (spec 06)。

`{service}-{env}` Workspace への notification は initial 実装ではオプション (terminal なため次に dispatch する先が無い)。

---

## Cloud Run router の責務

- TFC notification 受信 (HTTP POST endpoint)
- HMAC signature 検証 (`X-TFE-Notification-Signature` header)
- payload 解析 (workspace_name / run_status / run_id 等)
- stage 判定 (workspace_name パターンマッチ)
- 対象 (service, env, source_repo) の特定
- GitHub repository_dispatch 発火
- アクセスログ + Cloud Logging 出力

### 非対象

- TFC Run の起動・キャンセル
- TFC Workspace の作成・削除・Variable 更新
- Terraform state の直接読み書き
- billing-accounts.yml の参照

router は **routing primitive** に限定し、業務ロジック (billing 解決, settings 解釈) は Action 側に集約する。

---

## stage 判定ロジック

```text
workspace_name == "project-factory-{service}" pattern && run_status == "applied"
  → Project Factory stage 完了
  → service = workspace_name から正規表現抽出
  → env / source_repo を取得 (下記)
  → source_repo に repository_dispatch (event_type = firebase_platform_requested)

workspace_name matches "{service}-{env}" pattern && run_status in (applied, errored)
  → Firebase Platform stage 完了 (terminal)
  → initial 実装では何もしない
  → 将来は通知集約 (Slack 等) や監視 metric 出力に拡張可能
```

routing rule は Cloud Run の環境変数で regex として設定し、組織ごとの命名規約に対応できるようにする。

---

## (service, env, source_repo) の特定方法

`project-factory-{service}` の `workspace_name` から `service` は取得できるが、`env` と `source_repo` は payload に含まれない。実装時に下記いずれかを選択する。

### Option A: TFC API で run_id から Run 詳細を取得

- Cloud Run が `GET /api/v2/runs/{run_id}` および関連 endpoint で Variables / Outputs を fetch
- Action A 側で env / source_repo を Run の Run Variables または Workspace Outputs に乗せる規約を設ける
- **メリット**: webhook payload を最小に保てる
- **デメリット**: 追加 API 呼び出し (latency, TFC token 消費)

### Option B: run_message に metadata を JSON encode

- Action A が Run 起動時に `run_message = '{"service":"X","env":"Y","source_repo":"owner/name"}'` の形で metadata を埋める
- Cloud Run は run_message を parse するだけで済む
- **メリット**: 追加 API 呼び出し不要。webhook payload のみで完結
- **デメリット**: run_message は本来人間向けの free text なので、運用ルールで縛る必要あり

実装時に A or B を選択する。両者は内部実装の差異であり、Action A の output 仕様 (spec 06) でいずれにも対応可能にしておく。

---

## Project Repository 側の Workflow 構造

```text
Project Repository/
└── .github/
    └── workflows/
        ├── project-factory-trigger.yml   # Action A を呼ぶ
        └── firebase-platform-trigger.yml # Action B を呼ぶ
```

### project-factory-trigger.yml (例)

```yaml
on:
  push:
    branches: [dev, stg, main]
    paths: [terraform/settings.yml]

jobs:
  dispatch:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - id: env
        run: |
          case "${{ github.ref_name }}" in
            main) echo "env=prd" >> "$GITHUB_OUTPUT" ;;
            stg)  echo "env=stg" >> "$GITHUB_OUTPUT" ;;
            dev)  echo "env=dev" >> "$GITHUB_OUTPUT" ;;
          esac

      - uses: {namespace}/terraform-gcp-project-factory/actions/dispatch@v1
        with:
          service: my-service
          environment: ${{ steps.env.outputs.env }}
          settings_path: terraform/settings.yml
          tfc_org: ${{ vars.TFC_ORG }}
          billing_registry_repo: my-org/infra-config
          github_app_id: ${{ secrets.INFRA_APP_ID }}
          github_app_private_key: ${{ secrets.INFRA_APP_PRIVATE_KEY }}
          tfc_token: ${{ secrets.TFC_TOKEN }}
```

### firebase-platform-trigger.yml (例)

```yaml
on:
  repository_dispatch:
    types: [firebase_platform_requested]

jobs:
  dispatch:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          ref: ${{ github.event.client_payload.ref }}

      - uses: {namespace}/terraform-google-firebase-project-platform/actions/dispatch@v1
        with:
          service: ${{ github.event.client_payload.service }}
          environment: ${{ github.event.client_payload.environment }}
          settings_path: terraform/settings.yml
          tfc_org: ${{ vars.TFC_ORG }}
          tfc_token: ${{ secrets.TFC_TOKEN }}
```

---

## Cloud Run router の repository 配置

```text
terraform-google-firebase-project-platform/
├── main.tf                      # module 本体
├── modules/
├── README.md
├── cloud-run-router/            # reference implementation
│   ├── src/                     # commit する (実装本体)
│   │   ├── index.ts             # entry point
│   │   ├── signature.ts         # HMAC 検証
│   │   ├── tfc-client.ts        # TFC API
│   │   ├── github-client.ts     # GitHub API (App auth + dispatch)
│   │   ├── router.ts            # workspace_name → next-stage routing
│   │   └── config.ts            # env var schema
│   ├── package.json
│   ├── README.md                # deploy 手順
│   └── .gitignore               # deploy/ を ignore
```

`deploy/` 配下の Dockerfile / cloudbuild.yaml / Terraform manifest 等は **利用者が自組織で構成** する。

ディレクトリ名 `cloud-run-router/` は仮称。`router/` `webhook-router/` など組織の慣習に合わせて変更可能。

---

## Cloud Run の deploy 想定

- **配置先**: 利用者の GCP (例: `infra-bootstrap` Project 配下、または別途 ops project)
- **認証 / アクセス制御**:
  - TFC HMAC verification 必須
  - (任意) Cloud Armor で TFC IP allowlist を適用
  - (任意) Cloud Run の ingress を internal にして VPC 経由のみにする
- **環境変数 (例)**:
  ```text
  TFC_NOTIFICATION_SECRET=...       # HMAC 共有 secret
  TFC_API_TOKEN=...                 # TFC API 読み取り用 (Option A 採用時)
  GITHUB_APP_ID=...
  GITHUB_APP_PRIVATE_KEY=...        # Secret Manager 経由推奨
  WORKSPACE_NAME_PATTERN=^project-factory-(?<service>.+)$
  DISPATCH_EVENT_TYPE=firebase_platform_requested
  ```
- **Cloud Run SA の最小権限**:
  - TFC API: read-only (Option A 採用時のみ; Cloud Run には不要、API token 経由)
  - Secret Manager: secret accessor
  - GCP 内では特に高権限不要

---

## セキュリティ

- **HMAC signature 検証** を必須化
  - `X-TFE-Notification-Signature` header と本文を共有 secret で HMAC-SHA512 比較
  - secret は Secret Manager に格納し Cloud Run にマウント
- **TFC IP allowlist** (推奨): Cloud Armor で TFC の outbound IP を絞る
- **GitHub App credentials**: Secret Manager 格納 + Cloud Run 起動時マウント
- **Cloud Run SA**: 最小権限。Secret Manager accessor のみ
- **audit log**: Cloud Logging へ全 request を記録 (run_id / workspace_name / dispatch 先 / 結果)
- **dispatch payload の検証**: Cloud Run は受信 payload を信用しすぎず、workspace_name 形式や status enum を厳密に検証

---

## Phase 1 との共存戦略

| 状態 | Cloud Run router | Project Repo workflow | 動作 |
|---|---|---|---|
| Phase 1 only | 未デプロイ | infra-orchestrator 経由 (repository_dispatch) | polling 方式 |
| 移行期 | デプロイ済 | service ごとに opt-in 切り替え可 | service 単位で混在可 |
| Phase 2 only | デプロイ済 | Action A/B 直接 call | webhook 方式 |

Workspace に notification を設定しない限り Cloud Run は呼ばれない。  
notification を後から追加するだけで Phase 1 → Phase 2 移行可能。

---

## 完了条件

- `terraform-google-firebase-project-platform/cloud-run-router/src/` に reference 実装が commit されている
- `deploy/` が `.gitignore` で除外されている
- `cloud-run-router/README.md` に deploy 手順が記載されている
- HMAC 検証が必須化されている
- workspace_name pattern による stage 判定が動作する
- (service, env, source_repo) 特定方法が Option A または B のいずれかで実装されている
- TFC notification → Cloud Run → GitHub repository_dispatch の chain が動作する
- Project Repository の workflow から Action A → Cloud Run → Action B の Phase 2 完走が可能
- Phase 1 (polling) との共存が破壊されない
