# 역할별 호스트 방화벽(ufw) 규칙과 cloud-init — 플랫폼과 무관한 정의.
# 기준 문서: docs/network.md 2절. 표를 바꾸면 여기도 같이 바꾼다.

locals {
  ip = { for name, vm in var.vms : name => vm.ip }

  # ufw 규칙 (default deny incoming 위에 허용만 추가)
  ufw_rules = {
    lb = [
      "allow proto tcp from any to any port 80,443",
      "allow proto tcp from ${local.ip.mon} to any port 22",
      "allow proto tcp from ${local.ip.mon} to any port 9100,9113",
    ]
    web01 = [
      "allow proto tcp from ${local.ip.lb} to any port 8000",
      "allow proto tcp from ${local.ip.mon} to any port 8000",
      "allow proto tcp from ${local.ip.mon} to any port 22",
      "allow proto tcp from ${local.ip.mon} to any port 9100",
    ]
    web02 = [
      "allow proto tcp from ${local.ip.lb} to any port 8000",
      "allow proto tcp from ${local.ip.mon} to any port 8000",
      "allow proto tcp from ${local.ip.mon} to any port 22",
      "allow proto tcp from ${local.ip.mon} to any port 9100",
    ]
    db = [
      "allow proto tcp from ${local.ip.web01} to any port 5432",
      "allow proto tcp from ${local.ip.web02} to any port 5432",
      "allow proto tcp from ${local.ip.mon} to any port 22",
      "allow proto tcp from ${local.ip.mon} to any port 9100,9187",
    ]
    cache = [
      "allow proto tcp from ${local.ip.web01} to any port 6379",
      "allow proto tcp from ${local.ip.web02} to any port 6379",
      "allow proto tcp from ${local.ip.mon} to any port 22",
      "allow proto tcp from ${local.ip.mon} to any port 9100,9121",
    ]
    # mon:22 은 가상 라우터 방화벽(admin_source_cidr)에서 1차로 거른다.
    # 포트포워딩 후 출발지 IP가 그대로 보이는지 확인되면 여기서도 좁힌다(TODO).
    mon = concat(
      ["allow proto tcp from any to any port 22"],
      [for name, addr in local.ip : "allow proto tcp from ${addr} to any port 3100" if name != "mon"],
    )
  }

  user_data = {
    for name, vm in var.vms : name => templatefile("${path.module}/templates/base.cloudinit.tftpl", {
      hostname  = name
      ssh_keys  = var.ssh_public_keys
      ufw_rules = local.ufw_rules[name]
    })
  }
}
