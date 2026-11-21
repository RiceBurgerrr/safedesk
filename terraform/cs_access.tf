# 외부 경계: 포트포워딩 / 인바운드 방화벽 / 아웃바운드(egress) 방화벽
# 기준 문서: docs/network.md 1절

# provider 0.5.0 에서 cloudstack_network 의 source NAT IP 가 null 로 오는 버그 우회:
# 자동 할당된 Source NAT 공인 IP 를 data source 로 조회 (교수님 레포 w3 패턴)
data "cloudstack_ipaddress" "source_nat" {
  filter {
    name  = "zone_name"
    value = var.zone_name
  }

  filter {
    name  = "is_source_nat"
    value = "true"
  }

  depends_on = [cloudstack_instance.vm]
}

# E1·E2: 서비스 → lb,  E3: 관리 SSH → mon(bastion)
resource "cloudstack_port_forward" "this" {
  ip_address_id = data.cloudstack_ipaddress.source_nat.id

  forward {
    protocol           = "tcp"
    private_port       = 80
    public_port        = 80
    virtual_machine_id = cloudstack_instance.vm["lb"].id
  }

  forward {
    protocol           = "tcp"
    private_port       = 443
    public_port        = 443
    virtual_machine_id = cloudstack_instance.vm["lb"].id
  }

  forward {
    protocol           = "tcp"
    private_port       = 22
    public_port        = var.bastion_public_port
    virtual_machine_id = cloudstack_instance.vm["mon"].id
  }
}

resource "cloudstack_firewall" "ingress" {
  ip_address_id = data.cloudstack_ipaddress.source_nat.id

  # E1·E2: 서비스
  rule {
    cidr_list = ["0.0.0.0/0"]
    protocol  = "tcp"
    ports     = ["80", "443"]
  }

  # E3: 관리 SSH — VPN SNAT 주소에서만
  rule {
    cidr_list = [var.admin_source_cidr]
    protocol  = "tcp"
    ports     = [tostring(var.bastion_public_port)]
  }
}

# O1·O2: DNS, 패키지 설치만 허용
# NTP(123/udp)는 의도적으로 넣지 않음 — 시계 drift 실측 후 결정 (docs/network.md 4절)
resource "cloudstack_egress_firewall" "this" {
  network_id = cloudstack_network.main.id

  rule {
    cidr_list = ["0.0.0.0/0"]
    protocol  = "tcp"
    ports     = ["80", "443"]
  }

  rule {
    cidr_list = ["0.0.0.0/0"]
    protocol  = "udp"
    ports     = ["53"]
  }
}
