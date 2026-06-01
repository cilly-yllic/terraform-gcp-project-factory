#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
ENV_FILE="${REPO_ROOT}/.env"

# --- Fixed values ---
TFC_OIDC_ISSUER_URI="https://app.terraform.io"
TFC_OIDC_ALLOWED_AUDIENCE="https://app.terraform.io"

# --- Required APIs ---
REQUIRED_APIS=(
  cloudresourcemanager.googleapis.com
  serviceusage.googleapis.com
  iam.googleapis.com
  iamcredentials.googleapis.com
  sts.googleapis.com
  cloudbilling.googleapis.com
)

# --- Required environment variables ---
REQUIRED_VARS=(
  BOOTSTRAP_PROJECT_ID
  BOOTSTRAP_PROJECT_NAME
  BILLING_ACCOUNT_ID
  TERRAFORM_PROJECT_FACTORY_SA_ID
  WORKLOAD_IDENTITY_POOL_ID
  WORKLOAD_IDENTITY_PROVIDER_ID
  TFC_ORGANIZATION_NAME
)

###############################################################################
# Utility
###############################################################################

info()  { echo "[INFO]  $*"; }
error() { echo "[ERROR] $*" >&2; exit 1; }

###############################################################################
# Load .env
###############################################################################

load_env() {
  if [[ ! -f "${ENV_FILE}" ]]; then
    error ".env file not found at ${ENV_FILE}. Copy scripts/bootstrap.example.env to .env and fill in your values."
  fi
  # shellcheck source=/dev/null
  source "${ENV_FILE}"
}

###############################################################################
# Validation
###############################################################################

check_commands() {
  info "Checking required commands..."
  if ! command -v gcloud &>/dev/null; then
    error "Required command not found: gcloud"
  fi
  info "All required commands are available."
}

check_gcloud_auth() {
  info "Checking gcloud authentication..."
  if ! gcloud auth print-access-token &>/dev/null; then
    error "Not authenticated with gcloud. Run: gcloud auth login"
  fi
  info "gcloud is authenticated."
}

check_required_vars() {
  info "Checking required environment variables..."
  local missing=()
  for var in "${REQUIRED_VARS[@]}"; do
    if [[ -z "${!var:-}" ]]; then
      missing+=("${var}")
    fi
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    error "Missing required environment variables: ${missing[*]}"
  fi
  info "All required environment variables are set."
}

check_org_folder() {
  info "Checking ORGANIZATION_ID / FOLDER_ID..."
  local org="${ORGANIZATION_ID:-}"
  local folder="${FOLDER_ID:-}"

  if [[ -n "${org}" && -n "${folder}" ]]; then
    error "Both ORGANIZATION_ID and FOLDER_ID are set. Specify only one."
  fi
  if [[ -z "${org}" && -z "${folder}" ]]; then
    error "Neither ORGANIZATION_ID nor FOLDER_ID is set. Specify one."
  fi
  if [[ -n "${org}" ]]; then
    info "Using ORGANIZATION_ID=${org}"
  else
    info "Using FOLDER_ID=${folder}"
  fi
}

check_billing_account() {
  info "Checking Billing Account ${BILLING_ACCOUNT_ID}..."
  if ! gcloud billing accounts describe "${BILLING_ACCOUNT_ID}" &>/dev/null; then
    error "Billing Account ${BILLING_ACCOUNT_ID} not found or not accessible."
  fi
  info "Billing Account ${BILLING_ACCOUNT_ID} exists."
}

###############################################################################
# Resource existence helpers
###############################################################################

project_exists() {
  gcloud projects describe "${BOOTSTRAP_PROJECT_ID}" &>/dev/null
}

sa_email() {
  echo "${TERRAFORM_PROJECT_FACTORY_SA_ID}@${BOOTSTRAP_PROJECT_ID}.iam.gserviceaccount.com"
}

sa_exists() {
  gcloud iam service-accounts describe "$(sa_email)" \
    --project="${BOOTSTRAP_PROJECT_ID}" &>/dev/null
}

pool_exists() {
  gcloud iam workload-identity-pools describe "${WORKLOAD_IDENTITY_POOL_ID}" \
    --project="${BOOTSTRAP_PROJECT_ID}" \
    --location="global" &>/dev/null
}

provider_exists() {
  gcloud iam workload-identity-pools providers describe "${WORKLOAD_IDENTITY_PROVIDER_ID}" \
    --project="${BOOTSTRAP_PROJECT_ID}" \
    --location="global" \
    --workload-identity-pool="${WORKLOAD_IDENTITY_POOL_ID}" &>/dev/null
}

###############################################################################
# check subcommand
###############################################################################

run_check() {
  check_commands
  check_gcloud_auth
  check_required_vars
  check_org_folder
  check_billing_account

  info "Checking Project ${BOOTSTRAP_PROJECT_ID}..."
  if project_exists; then
    info "Project ${BOOTSTRAP_PROJECT_ID} exists."
  else
    info "Project ${BOOTSTRAP_PROJECT_ID} does not exist (will be created on apply)."
  fi

  info "Checking Service Account ${TERRAFORM_PROJECT_FACTORY_SA_ID}..."
  if project_exists && sa_exists; then
    info "Service Account $(sa_email) exists."
  else
    info "Service Account $(sa_email) does not exist (will be created on apply)."
  fi

  info "Checking Workload Identity Pool ${WORKLOAD_IDENTITY_POOL_ID}..."
  if project_exists && pool_exists; then
    info "Workload Identity Pool ${WORKLOAD_IDENTITY_POOL_ID} exists."
  else
    info "Workload Identity Pool ${WORKLOAD_IDENTITY_POOL_ID} does not exist (will be created on apply)."
  fi

  info "Checking Workload Identity Provider ${WORKLOAD_IDENTITY_PROVIDER_ID}..."
  if project_exists && pool_exists && provider_exists; then
    info "Workload Identity Provider ${WORKLOAD_IDENTITY_PROVIDER_ID} exists."
  else
    info "Workload Identity Provider ${WORKLOAD_IDENTITY_PROVIDER_ID} does not exist (will be created on apply)."
  fi

  info "Check completed."
}

###############################################################################
# apply subcommand
###############################################################################

confirm_apply() {
  if [[ "${CONFIRM_BEFORE_APPLY:-true}" == "true" ]]; then
    echo ""
    echo "The following resources will be created (if not already present):"
    echo "  - GCP Project: ${BOOTSTRAP_PROJECT_ID}"
    echo "  - Billing link: ${BILLING_ACCOUNT_ID} -> ${BOOTSTRAP_PROJECT_ID}"
    echo "  - APIs: ${REQUIRED_APIS[*]}"
    echo "  - Service Account: $(sa_email)"
    echo "  - Workload Identity Pool: ${WORKLOAD_IDENTITY_POOL_ID}"
    echo "  - Workload Identity Provider: ${WORKLOAD_IDENTITY_PROVIDER_ID}"
    echo ""
    read -r -p "Proceed? [y/N] " answer
    if [[ "${answer}" != "y" && "${answer}" != "Y" ]]; then
      info "Aborted."
      exit 0
    fi
  fi
}

create_project() {
  info "Creating Project ${BOOTSTRAP_PROJECT_ID}..."
  if project_exists; then
    info "Project ${BOOTSTRAP_PROJECT_ID} already exists. Skipping."
    return
  fi

  local parent_flag
  if [[ -n "${FOLDER_ID:-}" ]]; then
    parent_flag="--folder=${FOLDER_ID}"
  else
    parent_flag="--organization=${ORGANIZATION_ID}"
  fi

  gcloud projects create "${BOOTSTRAP_PROJECT_ID}" \
    --name="${BOOTSTRAP_PROJECT_NAME}" \
    "${parent_flag}"

  info "Project ${BOOTSTRAP_PROJECT_ID} created."
}

link_billing() {
  info "Linking Billing Account ${BILLING_ACCOUNT_ID} to ${BOOTSTRAP_PROJECT_ID}..."

  local current
  current="$(gcloud billing projects describe "${BOOTSTRAP_PROJECT_ID}" \
    --format='value(billingAccountName)' 2>/dev/null || true)"

  if [[ "${current}" == "billingAccounts/${BILLING_ACCOUNT_ID}" ]]; then
    info "Billing Account already linked. Skipping."
    return
  fi

  gcloud billing projects link "${BOOTSTRAP_PROJECT_ID}" \
    --billing-account="${BILLING_ACCOUNT_ID}"

  info "Billing Account linked."
}

enable_apis() {
  info "Enabling required APIs on ${BOOTSTRAP_PROJECT_ID}..."
  gcloud services enable "${REQUIRED_APIS[@]}" \
    --project="${BOOTSTRAP_PROJECT_ID}"
  info "APIs enabled."
}

create_service_account() {
  info "Creating Service Account ${TERRAFORM_PROJECT_FACTORY_SA_ID}..."
  if sa_exists; then
    info "Service Account $(sa_email) already exists. Skipping."
    return
  fi

  gcloud iam service-accounts create "${TERRAFORM_PROJECT_FACTORY_SA_ID}" \
    --project="${BOOTSTRAP_PROJECT_ID}" \
    --display-name="${TERRAFORM_PROJECT_FACTORY_SA_DISPLAY_NAME:-Terraform Project Factory}"

  info "Service Account $(sa_email) created."
}

grant_iam() {
  info "Granting IAM roles to $(sa_email)..."

  local member
  member="serviceAccount:$(sa_email)"

  # --- Organization or Folder level ---
  if [[ -n "${ORGANIZATION_ID:-}" ]]; then
    local org_roles=(
      roles/resourcemanager.projectCreator
      roles/resourcemanager.projectIamAdmin
    )
    for role in "${org_roles[@]}"; do
      info "  Org: ${role}"
      gcloud organizations add-iam-policy-binding "${ORGANIZATION_ID}" \
        --member="${member}" \
        --role="${role}" \
        --quiet
    done
  else
    local folder_roles=(
      roles/resourcemanager.projectCreator
      roles/resourcemanager.projectIamAdmin
    )
    for role in "${folder_roles[@]}"; do
      info "  Folder: ${role}"
      gcloud resource-manager folders add-iam-policy-binding "${FOLDER_ID}" \
        --member="${member}" \
        --role="${role}" \
        --quiet
    done
  fi

  # --- Billing Account ---
  info "  Billing: roles/billing.user"
  gcloud billing accounts add-iam-policy-binding "${BILLING_ACCOUNT_ID}" \
    --member="${member}" \
    --role="roles/billing.user" \
    --quiet

  # --- infra-bootstrap Project ---
  local project_roles=(
    roles/iam.serviceAccountAdmin
    roles/iam.workloadIdentityPoolAdmin
  )
  for role in "${project_roles[@]}"; do
    info "  Project: ${role}"
    gcloud projects add-iam-policy-binding "${BOOTSTRAP_PROJECT_ID}" \
      --member="${member}" \
      --role="${role}" \
      --quiet
  done

  info "IAM roles granted."
}

create_workload_identity_pool() {
  info "Creating Workload Identity Pool ${WORKLOAD_IDENTITY_POOL_ID}..."
  if pool_exists; then
    info "Workload Identity Pool ${WORKLOAD_IDENTITY_POOL_ID} already exists. Skipping."
    return
  fi

  gcloud iam workload-identity-pools create "${WORKLOAD_IDENTITY_POOL_ID}" \
    --project="${BOOTSTRAP_PROJECT_ID}" \
    --location="global" \
    --display-name="${WORKLOAD_IDENTITY_POOL_DISPLAY_NAME:-Terraform Cloud}"

  info "Workload Identity Pool created."
}

create_workload_identity_provider() {
  info "Creating Workload Identity Provider ${WORKLOAD_IDENTITY_PROVIDER_ID}..."
  if provider_exists; then
    info "Workload Identity Provider ${WORKLOAD_IDENTITY_PROVIDER_ID} already exists. Skipping."
    return
  fi

  gcloud iam workload-identity-pools providers create-oidc "${WORKLOAD_IDENTITY_PROVIDER_ID}" \
    --project="${BOOTSTRAP_PROJECT_ID}" \
    --location="global" \
    --workload-identity-pool="${WORKLOAD_IDENTITY_POOL_ID}" \
    --display-name="${WORKLOAD_IDENTITY_PROVIDER_DISPLAY_NAME:-Terraform Cloud}" \
    --issuer-uri="${TFC_OIDC_ISSUER_URI}" \
    --allowed-audiences="${TFC_OIDC_ALLOWED_AUDIENCE}" \
    --attribute-mapping="\
google.subject=assertion.sub,\
attribute.terraform_organization=assertion.terraform_organization_name,\
attribute.terraform_project=assertion.terraform_project_name,\
attribute.terraform_workspace=assertion.terraform_workspace_name,\
attribute.terraform_run_phase=assertion.terraform_run_phase" \
    --attribute-condition="assertion.terraform_organization_name == \"${TFC_ORGANIZATION_NAME}\""

  info "Workload Identity Provider created."
}

grant_wif_impersonation() {
  info "Granting workloadIdentityUser to TFC organization ${TFC_ORGANIZATION_NAME}..."

  local project_number
  project_number="$(gcloud projects describe "${BOOTSTRAP_PROJECT_ID}" \
    --format='value(projectNumber)')"

  local member="principalSet://iam.googleapis.com/projects/${project_number}/locations/global/workloadIdentityPools/${WORKLOAD_IDENTITY_POOL_ID}/attribute.terraform_organization/${TFC_ORGANIZATION_NAME}"

  gcloud iam service-accounts add-iam-policy-binding "$(sa_email)" \
    --project="${BOOTSTRAP_PROJECT_ID}" \
    --role="roles/iam.workloadIdentityUser" \
    --member="${member}" \
    --quiet

  info "WIF impersonation binding created."
}

run_apply() {
  check_commands
  check_gcloud_auth
  check_required_vars
  check_org_folder
  check_billing_account

  confirm_apply

  create_project
  link_billing
  enable_apis
  create_service_account
  grant_iam
  create_workload_identity_pool
  create_workload_identity_provider
  grant_wif_impersonation

  info "Bootstrap apply completed."
  echo ""
  print_env
}

###############################################################################
# print-env subcommand
###############################################################################

print_env() {
  local project_number
  project_number="$(gcloud projects describe "${BOOTSTRAP_PROJECT_ID}" \
    --format='value(projectNumber)')"

  local provider_full_name="projects/${project_number}/locations/global/workloadIdentityPools/${WORKLOAD_IDENTITY_POOL_ID}/providers/${WORKLOAD_IDENTITY_PROVIDER_ID}"

  echo "============================================"
  echo " Terraform Cloud Workspace Variables"
  echo "============================================"
  echo ""
  echo "TFC_GCP_PROVIDER_AUTH=true"
  echo "TFC_GCP_RUN_SERVICE_ACCOUNT_EMAIL=$(sa_email)"
  echo "TFC_GCP_WORKLOAD_PROVIDER_NAME=${provider_full_name}"
  echo "GOOGLE_PROJECT=${BOOTSTRAP_PROJECT_ID}"
  echo ""
}

run_print_env() {
  check_commands
  check_gcloud_auth
  check_required_vars

  if ! project_exists; then
    error "Project ${BOOTSTRAP_PROJECT_ID} does not exist. Run 'make bootstrap' first."
  fi

  print_env
}

###############################################################################
# main
###############################################################################

main() {
  load_env

  local subcommand="${1:-}"
  case "${subcommand}" in
    check)
      run_check
      ;;
    apply)
      run_apply
      ;;
    print-env)
      run_print_env
      ;;
    *)
      error "Usage: $0 {check|apply|print-env}"
      ;;
  esac
}

main "$@"
