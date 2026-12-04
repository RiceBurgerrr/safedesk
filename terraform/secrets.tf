# 서비스 시크릿 — Terraform이 생성하고 state(커밋 금지)에만 보관한다.
# 사람이 값을 만들거나 tfvars·채팅에 적을 일이 없다.
#
# 전달 경로: VM user_data(cloud-init) → 각 VM의 0600 파일
#   알려진 한계: user_data는 해당 VM 안(메타데이터)과 클라우드 관리자에게 보인다.
#   → VM마다 "필요한 시크릿만" 넘긴다 (db는 DB 비번만, cache는 Redis 비번만)
# 교체: terraform apply -replace=random_password.db 등 (해당 VM도 재생성 필요)

resource "random_password" "db" {
  length  = 32
  special = false # 연결 문자열·SQL에 그대로 넣기 위해 영숫자만
}

resource "random_password" "redis" {
  length  = 32
  special = false
}

resource "random_password" "ip_salt" {
  length  = 48
  special = false
}

resource "random_password" "admin_token" {
  length  = 40
  special = false
}

# Fernet 키: 32바이트 urlsafe base64
resource "random_bytes" "enc_key" {
  length = 32
}

# mon → db 백업 전용 키. db 쪽에서 pg_dump 한 명령만 실행되도록 강제(command=)
resource "tls_private_key" "backup" {
  algorithm = "ED25519"
}

locals {
  enc_key = replace(replace(random_bytes.enc_key.base64, "+", "-"), "/", "_")
}

# Grafana 관리자 (mon 127.0.0.1, SSH 터널로만 접근)
resource "random_password" "grafana" {
  length  = 32
  special = false
}
