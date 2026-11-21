# DKU Solid Cloud (Apache CloudStack)
# 자격증명은 terraform.tfvars(커밋 금지)에서만 주입한다.
provider "cloudstack" {
  api_url    = var.api_url
  api_key    = var.api_key
  secret_key = var.secret_key
}
