# ---------------------------------------------------------------------------
# 접속 정보 — terraform.tfvars에서 주입 (커밋 금지)
# ---------------------------------------------------------------------------
variable "api_url" {
  description = "CloudStack API 엔드포인트"
  type        = string
  default     = "https://dku.kloud.zone/client/api"
}

variable "api_key" {
  description = "CloudStack API Key"
  type        = string
  sensitive   = true
}

variable "secret_key" {
  description = "CloudStack Secret Key"
  type        = string
  sensitive   = true
}

variable "async_timeout" {
  description = "CloudStack 비동기 작업 대기 시간(초). 기본 900초로는 공유 환경에서 VM 생성이 타임아웃났다"
  type        = number
  default     = 2400
}

variable "name_prefix" {
  description = "자원 이름 접두사(학번 등). VM 이름은 <역할>-<name_prefix>"
  type        = string
}

# ---------------------------------------------------------------------------
# 플랫폼 공통값
# ---------------------------------------------------------------------------
variable "zone_name" {
  description = "CloudStack Zone 이름"
  type        = string
  default     = "DKU"
}

variable "template_name" {
  description = "VM 템플릿 이름 (data 조회 시 ^...$ 앵커로 정확히 일치시킨다)"
  type        = string
  default     = "Ubuntu_24.04"
}

variable "template_filter" {
  description = "템플릿 검색 범위"
  type        = string
  default     = "featured"
}

variable "root_disk_size" {
  description = "루트 디스크(GB). Solid Cloud는 20GB로 고정 생성되므로 20이 아니면 plan마다 교체가 뜬다"
  type        = number
  default     = 20
}

# ---------------------------------------------------------------------------
# 네트워크
# ---------------------------------------------------------------------------
variable "network_cidr" {
  description = "격리 네트워크 CIDR"
  type        = string
  default     = "192.168.0.0/24"
}

variable "network_offering" {
  description = "격리 네트워크 오퍼링"
  type        = string
  default     = "DefaultIsolatedNetworkOfferingWithSourceNatService"
}

variable "admin_source_cidr" {
  description = "관리 SSH(bastion) 허용 출발지. VPN 트래픽은 SNAT되어 10.0.0.10으로 보인다(강사 공지). 0.0.0.0/0 금지"
  type        = string
  default     = "10.0.0.10/32"

  validation {
    condition     = var.admin_source_cidr != "0.0.0.0/0" && can(cidrhost(var.admin_source_cidr, 0))
    error_message = "admin_source_cidr는 유효한 CIDR이어야 하고 0.0.0.0/0일 수 없다."
  }
}

variable "bastion_public_port" {
  description = "mon(bastion) SSH 포트포워딩 공인 포트"
  type        = number
  default     = 2222
}

# ---------------------------------------------------------------------------
# 접근 — SSH 공개키 (콘솔 키페어 주입이 안 되는 플랫폼이라 cloud-init으로 넣는다)
# ---------------------------------------------------------------------------
variable "ssh_public_keys" {
  description = "ubuntu 계정에 넣을 SSH 공개키 목록. 비밀번호 로그인은 끈다"
  type        = list(string)

  validation {
    condition     = length(var.ssh_public_keys) > 0
    error_message = "공개키가 최소 1개 필요하다 (비밀번호 로그인을 끄므로 키가 없으면 접속 불가)."
  }
}

# ---------------------------------------------------------------------------
# VM 정의 — 플랫폼과 무관한 값 (홈랩 이전 시 그대로 재사용)
# ---------------------------------------------------------------------------
variable "vms" {
  description = "역할별 VM. key는 역할 이름(bastion/lb/web01/web02/db/cache/mon 필수), size는 Small/Medium 오퍼링 이름"
  type = map(object({
    ip   = string
    size = string
  }))

  default = {
    bastion = { ip = "192.168.0.5", size = "Small" }
    lb      = { ip = "192.168.0.10", size = "Small" }
    web01   = { ip = "192.168.0.21", size = "Small" }
    web02   = { ip = "192.168.0.22", size = "Small" }
    cache   = { ip = "192.168.0.31", size = "Small" }
    db      = { ip = "192.168.0.41", size = "Medium" }
    mon     = { ip = "192.168.0.51", size = "Medium" }
  }

  validation {
    condition     = alltrue([for r in ["bastion", "lb", "web01", "web02", "db", "cache", "mon"] : contains(keys(var.vms), r)])
    error_message = "vms에는 bastion, lb, web01, web02, db, cache, mon이 모두 있어야 한다 (방화벽 규칙이 이 이름을 참조)."
  }

  validation {
    condition     = alltrue([for v in var.vms : contains(["Small", "Medium"], v.size)])
    error_message = "size는 Small(1vCPU/2GB) 또는 Medium(2vCPU/4GB)만 허용한다."
  }

  # 계정 한도: 11/24 2배 증설 후 vCPU 16 / 메모리 32GB / 인스턴스 16 (evidence/infra/01-quota-doubled.png)
  # ai-log #01(한도 초과 설계) 재발 방지 — plan 단계에서 막는다
  validation {
    condition     = sum([for v in var.vms : lookup({ Small = 1, Medium = 2 }, v.size, 99)]) <= 16 && length(var.vms) <= 16
    error_message = "VM 구성이 계정 한도(vCPU 16, 인스턴스 16)를 넘는다."
  }
}
