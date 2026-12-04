terraform {
  required_version = ">= 1.5"

  required_providers {
    cloudstack = {
      source  = "cloudstack/cloudstack"
      version = "~> 0.5.0"
    }
    # 서비스 시크릿 자동 생성 (사람이 만들거나 tfvars에 적지 않음)
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    # mon → db 백업 전용 SSH 키
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }
}
