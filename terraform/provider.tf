# DKU Solid Cloud (Apache CloudStack)
# 자격증명은 terraform.tfvars(커밋 금지)에서만 주입한다.
provider "cloudstack" {
  api_url    = var.api_url
  api_key    = var.api_key
  secret_key = var.secret_key

  # 비동기 작업(VM 생성 등) 대기 시간(초). 기본 900초에서 공유 클라우드가 느릴 때
  # VM 6대가 타임아웃 → state 누락 → 수동 정리가 발생했다(11/21). 여유를 둔다.
  timeout = var.async_timeout
}
