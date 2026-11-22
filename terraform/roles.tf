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
    # mon:22 — 가상 라우터 방화벽(1차)에 더해 호스트에서도 VPN SNAT 주소로만 허용(2차).
    # 포트포워딩 후 출발지가 그대로 보이는 것을 확인함(11/22, $SSH_CLIENT = 10.0.0.10).
    mon = concat(
      ["allow proto tcp from ${var.admin_source_cidr} to any port 22"],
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
