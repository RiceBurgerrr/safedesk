# 역할별 호스트 방화벽(ufw) 규칙과 cloud-init — 플랫폼과 무관한 정의.
# 기준 문서: docs/network.md 2절. 표를 바꾸면 여기도 같이 바꾼다.

locals {
  ip = { for name, vm in var.vms : name => vm.ip }

  # ufw 규칙 (default deny incoming 위에 허용만 추가)
  # 관리 SSH: 외부 → bastion(VPN SNAT 주소만) → 각 호스트(bastion에서만)
  # 모니터링: mon → 각 호스트 exporter / 각 호스트 → mon:3100(로그)
  ssh_from_bastion = "allow proto tcp from ${local.ip.bastion} to any port 22"
  node_exp         = "allow proto tcp from ${local.ip.mon} to any port 9100"

  ufw_rules = {
    bastion = [
      "allow proto tcp from ${var.admin_source_cidr} to any port 22",
      local.node_exp,
    ]
    lb = [
      "allow proto tcp from any to any port 80,443",
      local.ssh_from_bastion,
      "allow proto tcp from ${local.ip.mon} to any port 9100,9113",
    ]
    web01 = [
      "allow proto tcp from ${local.ip.lb} to any port 8000",
      "allow proto tcp from ${local.ip.mon} to any port 8000",
      local.ssh_from_bastion,
      local.node_exp,
    ]
    web02 = [
      "allow proto tcp from ${local.ip.lb} to any port 8000",
      "allow proto tcp from ${local.ip.mon} to any port 8000",
      local.ssh_from_bastion,
      local.node_exp,
    ]
    db = [
      "allow proto tcp from ${local.ip.web01} to any port 5432",
      "allow proto tcp from ${local.ip.web02} to any port 5432",
      local.ssh_from_bastion,
      "allow proto tcp from ${local.ip.mon} to any port 22", # 15분 백업 pull (mon → db pg_dump)
      "allow proto tcp from ${local.ip.mon} to any port 9100,9187",
    ]
    cache = [
      "allow proto tcp from ${local.ip.web01} to any port 6379",
      "allow proto tcp from ${local.ip.web02} to any port 6379",
      local.ssh_from_bastion,
      "allow proto tcp from ${local.ip.mon} to any port 9100,9121",
    ]
    mon = concat(
      [local.ssh_from_bastion],
      [for name, addr in local.ip : "allow proto tcp from ${addr} to any port 3100" if name != "mon"],
      ["allow proto udp from ${var.network_cidr} to any port 123"], # 내부 NTP 서버
    )
  }

  # NTP (docs/network.md 5절, 11/29 결정 A안):
  #   외부 NTP는 mon만. 나머지는 mon을 시간 서버로 쓰고, 외부 123/udp는 호스트에서 차단.
  #   (CloudStack egress는 네트워크 단위라 123/udp를 열면 모든 VM에 열린다 → ufw outgoing으로 좁힘)
  ufw_out_rules = {
    for name, _ in var.vms : name => name == "mon" ? [] : [
      "allow out proto udp to ${local.ip.mon} port 123",
      "deny out proto udp to any port 123",
    ]
  }

  user_data = {
    for name, vm in var.vms : name => templatefile("${path.module}/templates/base.cloudinit.tftpl", {
      hostname      = name
      ssh_keys      = var.ssh_public_keys
      ufw_rules     = local.ufw_rules[name]
      ufw_out_rules = local.ufw_out_rules[name]
      ntp_server    = name == "mon"
      ntp_upstream  = local.ip.mon
      network_cidr  = var.network_cidr
    })
  }
}
