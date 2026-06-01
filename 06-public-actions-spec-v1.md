# 06. Public reusable GitHub Actions specification

## 目的

Project Repository が `terraform/settings.yml` を起点に Terraform Cloud Run を起動する処理を、**公開 GitHub Actions** として提供する。

これにより:

- Project Repository は infra-orchestrator (Phase 1) や独自実装に依存せず、最小の workflow で provisioning chain を駆動できる
- Phase 1 (polling) / Phase 2 (webhook) 双方の構成で同じ Action を再利用できる
- TFC API・settings.yml parse・billing 解決といった共通処理を 1 箇所に集約できる

---

## 公開する Action

| Action | 公開先 repo | 役割 |
|---|---|---|
| Action A: `dispatch-tfc-project-factory` | `{namespace}/terraform-gcp-project-factory` | settings.yml + branch 由来の env → Project Factory Run 起動 |
| Action B: `dispatch-tfc-firebase-platform` | `{namespace}/terraform-google-firebase-project-platform` | settings.yml + project-factory outputs → Firebase Platform Run 起動 |

各モジュールの repository 内に同梱し、`uses: {namespace}/{repo}/actions/dispatch@v1` で参照可能とする。

---

## 共通方針

- **TypeScript / Node.js** で実装 (JavaScript Action)
- 配置:

```text
{repo}/
├── ... (TF module 本体)
└── actions/
    └── dispatch/
        ├── action.yml
        ├── src/
        │   ├── index.ts
        │   └── ...
        ├── lib/              # internal shared lib (vendor copy)
        ├── dist/             # ncc bundle 出力 (commit する)
        ├── package.json
        ├── tsconfig.json
        └── README.md
```

- `lib/` には TFC API client / settings.yml parser / GitHub App auth 等の共通関数を配置
- 当面は **各 repo に `lib/` を手動コピー (vendor 方式)** で運用。後期に shared library (git subtree / npm private package) 化を検討
- **semver tag** (`v1.0.0`) で release。`v1` メジャー tag を最新 v1.x に追従させる

---

## Action A: dispatch-tfc-project-factory

### Inputs

```yaml
inputs:
  service:
    description: "service name"
    required: true
  environment:
    description: "target environment (dev/stg/prd)"
    required: true
  settings_path:
    description: "path to settings.yml within the calling repo"
    default: "terraform/settings.yml"
  tfc_org:
    description: "Terraform Cloud organization name"
    required: true
  tfc_workspace_name:
    description: "project-factory workspace name pattern (placeholders: {service})"
    default: "project-factory-{service}"
  parent_organization_id:
    description: "GCP Org ID (use one of organization_id or folder_id)"
    required: false
  parent_folder_id:
    description: "GCP Folder ID (use one of organization_id or folder_id)"
    required: false
  bootstrap_project_id:
    default: "infra-bootstrap"
  workload_identity_pool_id:
    default: "terraform-cloud"
  workload_identity_provider_id:
    default: "terraform-cloud"
  billing_registry_repo:
    description: "owner/repo of infra repo holding billing-accounts.yml"
    required: true
  billing_registry_path:
    default: "configs/billing-accounts.yml"
  github_app_id:
    description: "GitHub App ID with read access to billing_registry_repo"
    required: true
  github_app_private_key:
    description: "GitHub App private key (PEM)"
    required: true
  tfc_token:
    description: "Terraform Cloud API token"
    required: true
  enable_webhook_notification:
    description: "if true, ensure TFC notification config exists for Phase 2"
    default: "false"
  cloud_run_webhook_url:
    description: "Cloud Run router URL (required when enable_webhook_notification=true)"
    required: false
  cloud_run_webhook_secret:
    description: "HMAC secret shared with Cloud Run router"
    required: false
```

### Process

1. `settings.yml` 読み込み + schema 検証
2. `environments[environment]` を抽出 (`project_id` / `billing_account_key` 等)
3. GitHub App で `billing_registry_repo` を認証し、`billing_registry_path` を fetch
4. `billing_account_key` → `billing_account_id` 解決 (key 不在時は明示的エラー)
5. TFC API で `project-factory-{service}` Workspace を upsert
6. (Phase 2 用) `enable_webhook_notification=true` の場合、TFC notification config を upsert (HMAC secret 共有)
7. Workspace の `environments` Variable を fetch (etag 保持)
8. 対象 env の 1 entry を merge した新 map を生成
9. TFC API で `environments` Variable を update (etag による optimistic concurrency)。conflict 時は再 fetch + retry
10. Environment Variables を sync (TFC Dynamic Credentials):
    ```text
    TFC_GCP_PROVIDER_AUTH=true
    TFC_GCP_RUN_SERVICE_ACCOUNT_EMAIL=terraform-project-factory@infra-bootstrap.iam.gserviceaccount.com
    TFC_GCP_WORKLOAD_PROVIDER_NAME=projects/{n}/locations/global/workloadIdentityPools/{pool}/providers/{provider}
    GOOGLE_PROJECT=infra-bootstrap
    ```
11. Run を起動 (auto-apply: true)
12. (推奨) Run の `message` フィールドに metadata を JSON 埋め込み (Phase 2 webhook routing 用):
    ```json
    {"service":"...","environment":"...","source_repo":"owner/name","sha":"..."}
    ```

### Outputs

```yaml
outputs:
  run_id:
    description: "Terraform Cloud Run ID"
  run_url:
    description: "URL to the Run in TFC UI"
  workspace_id:
  workspace_name:
```

---

## Action B: dispatch-tfc-firebase-platform

### Inputs

```yaml
inputs:
  service:
    required: true
  environment:
    required: true
  settings_path:
    default: "terraform/settings.yml"
  tfc_org:
    required: true
  project_factory_workspace:
    description: "upstream workspace name pattern (placeholders: {service})"
    default: "project-factory-{service}"
  target_workspace:
    description: "this stage's workspace name pattern (placeholders: {service}, {environment})"
    default: "{service}-{environment}"
  tfc_token:
    required: true
  apply_policy:
    description: "auto | manual | env-based"
    default: "env-based"
```

### Process

1. `settings.yml` 読み込み + `environments[environment].firebase_platform` セクション抽出
2. TFC API で `project_factory_workspace` の outputs を取得し、当該 env の `project_id` / `project_number` / `terraform_service_account_email` を取り出す
3. `target_workspace` を upsert
4. Workspace の Variables を sync (`firebase_platform` の機能 flag を Terraform Variable に展開):
   - `project_id`
   - `firebase`, `firestore`, `storage`, `hosting`, `app_hosting`, `data_connect`, ... 各機能
5. Environment Variables を sync (TFC Dynamic Credentials):
   ```text
   TFC_GCP_PROVIDER_AUTH=true
   TFC_GCP_RUN_SERVICE_ACCOUNT_EMAIL=terraform-{service}-{environment}@infra-bootstrap.iam.gserviceaccount.com
   TFC_GCP_WORKLOAD_PROVIDER_NAME=projects/{n}/locations/global/workloadIdentityPools/{pool}/providers/{provider}
   GOOGLE_PROJECT={project_id}
   ```
6. Run を起動。auto-apply は `apply_policy` に従う:
   - `auto`: 全 env auto-apply
   - `manual`: 全 env 手動承認
   - `env-based` (default): dev = auto / stg, prd = manual

### Outputs

```yaml
outputs:
  run_id:
  run_url:
  workspace_id:
  workspace_name:
```

---

## Internal Library (共通)

両 Action が共有する関数群。各 repo の `actions/dispatch/lib/` に vendor copy で配置。

### TFC API Client (`lib/tfc/`)

- `Workspace.upsert(name, attrs)` - 名前検索 → update or create
- `Workspace.findByName(name)` / `Workspace.get(id)`
- `Variable.list(workspaceId)` / `Variable.update(id, value, etag)`
- `Notification.upsert(workspaceId, config)`
- `Run.create(workspaceId, opts)` / `Run.get(id)`
- `Workspace.outputs(id)`

### settings.yml parser (`lib/settings/`)

- YAML 読み込み
- Zod / valibot 等で schema validation
- `extractEnvironment(settings, env)` で対象 env を取り出し
- `extractFirebasePlatform(settings, env)` で firebase_platform セクション抽出

### billing-accounts.yml resolver (`lib/billing/`)

- YAML 読み込み + 検証
- `resolve(key) -> billing_account_id`
- key 不在時は明示的エラー

### GitHub App authentication (`lib/github/`)

- App credentials から installation token を取得
- target repo の content を fetch (`octokit.repos.getContent`)

### 共有ロジック (`lib/dispatch/`)

- `mergeEnvironmentsMap(existing, newEntry)` - read-modify-write 用 merge
- `expandWorkspaceName(pattern, vars)` - `{service}` / `{environment}` placeholder 展開
- `buildRunMessage(metadata)` - Phase 2 用 metadata JSON 構築

---

## ディレクトリ構成 (各 repo 内)

```text
{repo}/
├── ...
└── actions/
    └── dispatch/
        ├── action.yml
        ├── package.json
        ├── tsconfig.json
        ├── src/
        │   └── index.ts
        ├── lib/
        │   ├── tfc/
        │   ├── settings/
        │   ├── billing/         # Action A のみ
        │   ├── github/          # Action A のみ
        │   └── dispatch/
        ├── dist/                # ncc bundle (commit する)
        │   └── index.js
        └── README.md
```

`dist/` を commit するのは JavaScript Action の慣例 (Marketplace 公開時の依存解決のため)。

---

## Versioning / Release

- **semver tag** (`v1.0.0`, `v1.1.0`, `v2.0.0`)
- main branch から release tag を切る
- breaking change は major bump (`v2.0.0`)
- `v1` のような major-only tag を最新 minor/patch に追従させる
- 各 repo の release は独立 (Action A と Action B のバージョンは揃えない)
- README に migration guide を記載

利用者は `uses: {namespace}/{repo}/actions/dispatch@v1` のように major version 固定で参照する。

---

## Marketplace 公開

- 初期は public repo + tag refer のみで十分 (`uses: org/repo/actions/dispatch@v1`)
- マーケットプレイス公開する場合は `action.yml` の metadata 整備 (name / description / icon / color)
- マーケットプレイス公開は **任意** (必須ではない)

---

## セキュリティ

- `tfc_token` / `github_app_private_key` は GitHub Actions Secrets 経由でのみ受け取る
- Action 内部で credentials を log に出力しない (`core.setSecret()` で mask)
- TFC API への request は HTTPS + token auth
- `billing_account_id` は output に含めない (sensitive 扱い)
- Action の依存パッケージは Dependabot で監視
- `dist/` を commit する場合は build を CI で再生成し PR で差分確認

---

## Phase 1 / Phase 2 での利用パターン

### Phase 1 (polling)

```text
Project Repo merge
  → repository_dispatch
  → infra-orchestrator の Workflow A
    → 内部で Action A を call (uses)
    → Run 起動 → polling → applied 確認
  → workflow_call / workflow_dispatch
  → infra-orchestrator の Workflow B
    → 内部で Action B を call (uses)
    → Run 起動 → polling → applied / planned 確認
```

### Phase 2 (webhook)

```text
Project Repo merge to env branch
  → Project Repo の project-factory-trigger.yml
    → Action A 直接 call
    → Run 起動 → 即終了 (polling なし)
  → TFC notification → Cloud Run router (spec 05)
  → repository_dispatch → Project Repo
  → Project Repo の firebase-platform-trigger.yml
    → Action B 直接 call
    → Run 起動 → 即終了 (polling なし)
```

Action 自体は両 phase で同一実装。違いは **caller 側で polling するかどうか** のみ。  
polling は Action の責務ではない (Action は Run を起動して run_id を返すだけ)。  
caller (infra-orchestrator または webhook chain) が必要に応じて polling を行う。

---

## 完了条件

- `terraform-gcp-project-factory/actions/dispatch/` に Action A が実装され `action.yml` で参照可能
- `terraform-google-firebase-project-platform/actions/dispatch/` に Action B が実装され `action.yml` で参照可能
- 両 Action が `uses: {namespace}/{repo}/actions/dispatch@v1` の形で参照できる
- 内部共通ライブラリ (`lib/`) が両 repo に存在し機能等価
- Action A が `billing_account_key → billing_account_id` を GitHub App 経由で解決できる
- Action A が `environments` Variable の read-modify-write (etag 付き) を完遂できる
- Action A が (オプションで) TFC notification config を upsert できる
- Action B が project-factory outputs を取得し firebase_platform Run を起動できる
- Action A / B が Phase 1 (orchestrator 内 call) / Phase 2 (Project Repo workflow から直接 call) の双方で利用可能
- semver tag による versioning が運用されている
- `dist/` bundle が commit され、`uses: ...@v1` で外部 repo から参照できる
