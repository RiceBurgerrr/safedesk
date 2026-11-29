# 외부 경계: 포트포워딩 / 인바운드 방화벽 / 아웃바운드(egress) 방화벽
# 기준 문서: docs/network.md 1절

# provider 0.5.0 에서 cloudstack_network 의 source NAT IP 가 null 로 오는 버그 우회:
# 자동 할당된 Source NAT 공인 IP 를 data source 로 조회 (교수님 레포 w3 패턴)
# 알려진 동작: VM 에 변경이 있으면 이 조회가 apply 시점으로 미뤄져 IP 가 "known after apply"가 되고,
# 이를 참조하는 port_forward·firewall 이 교체(-/+)로 잡힌다. 같은 IP 로 수 초 내 재생성되므로 감수.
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

# E1·E2: 서비스 → lb,  E3: 관리 SSH → bastion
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
    virtual_machine_id = cloudstack_instance.vm["bastion"].id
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

# O1·O2: DNS, 패키지 설치 / O3: NTP
# NTP(123/udp): 7일 drift 실측 후 A안으로 허용(11/29, docs/network.md 5절).
#   이 규칙은 네트워크 전체에 적용되므로, mon 외 VM은 호스트 ufw outgoing에서 외부 123을 막는다(roles.tf)
resource "cloudstack_egress_firewall" "this" {
  network_id = cloudstack_network.main.id

  # egress 규칙은 가상 라우터에 적용된다. 라우터는 첫 VM 배치 때 생성되므로
  # 네트워크만 있고 라우터가 뜨는 중일 때 만들면 "Failed to create firewall rule"(530)이 났다(11/21).
  depends_on = [cloudstack_instance.vm]

  # CloudStack egress 규칙의 cidr_list 는 "목적지"가 아니라 "출발지(내부망)"다.
  # 0.0.0.0/0 으로 쓰면 클라우드가 네트워크 대역으로 바꿔 저장해 plan 마다 차이가 났다(11/22).
  # 목적지는 이 provider 로 제한할 수 없다 → 목적지 제한은 호스트 ufw 에서 한다(S4 개선안).
  rule {
    cidr_list = [var.network_cidr]
    protocol  = "tcp"
    ports     = ["80", "443"]
  }

  rule {
    cidr_list = [var.network_cidr]
    protocol  = "udp"
    ports     = ["53", "123"]
  }
}
