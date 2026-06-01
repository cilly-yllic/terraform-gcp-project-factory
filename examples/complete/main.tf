module "project_factory" {
  source = "../.."

  project_id                   = "myservice-prd-001"
  project_name                 = "My Service Production"
  org_id                       = "123456789012"
  billing_account_id           = "XXXXXX-XXXXXX-XXXXXX"
  terraform_service_account_id = "terraform-myservice-prd"
  tfc_workspace_name           = "myservice-prd"
  deletion_policy              = "PREVENT"

  labels = {
    env     = "prd"
    service = "myservice"
  }

  bootstrap_project_id          = "my-infra-bootstrap"
  workload_identity_pool_id     = "my-terraform-pool"
  workload_identity_provider_id = "my-terraform-provider"
}
