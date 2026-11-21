# ===== CloudStack 전용 (홈랩 이전 시 cs_*.tf 만 교체) =====
# 조회 방식은 교수님 레포 w3 패턴을 따른다.

data "cloudstack_zone" "this" {
  filter {
    name  = "name"
    value = var.zone_name
  }
}

data "cloudstack_template" "ubuntu" {
  template_filter = var.template_filter

  # filter.value 는 정규식 → 앵커 없으면 접두사가 같은 다른 템플릿이 뽑힌다
  filter {
    name  = "name"
    value = "^${var.template_name}$"
  }
}

data "cloudstack_service_offering" "size" {
  for_each = toset([for vm in var.vms : vm.size])

  filter {
    name  = "name"
    value = "^${each.key}$"
  }
}
