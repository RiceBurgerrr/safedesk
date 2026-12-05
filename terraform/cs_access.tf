# 외부 경계: 포트포워딩 / 인바운드 방화벽 / 아웃바운드(egress) 방화벽
# 기준 문서: docs/network.md 1절

# 서비스·관리 진입용 공인 IP — 자원으로 따로 받아 고정한다 (12/05 변경)
#
# 이전 방식: 라우터의 Source NAT IP를 data source로 조회(provider 0.5.0의 source_nat_ip null 버그 우회).
#   그 조회가 VM에 depends_on 이라, VM을 하나만 바꿔도 조회가 apply로 미뤄지고
#   → port_forward·firewall 이 매번 교체(-/+)됨 → 교체 중 외부 접속 단절,
#   12/04 VM 3대 동시 교체 때 "Failed to apply port forwarding rule"(530) 발생 (docs/verification.md)
# 지금 방식: IP 자체를 Terraform 자원으로 소유 → 규칙은 이 IP에 고정, web·db 등 교체와 무관.
#   lb·bastion 을 교체할 때만 해당 포워딩 대상(virtual_machine_id)이 바뀐다.
# depends_on: 첫 VM이 떠서 네트워크(가상 라우터)가 Implemented 된 뒤에 IP를 연결 (생성 순서만 보장, 교체 연쇄 없음)
resource "cloudstack_ipaddress" "service" {
  network_id = cloudstack_network.main.id

  depends_on = [cloudstack_instance.vm]
}

# E1·E2: 서비스 → lb,  E3: 관리 SSH → bastion
resource "cloudstack_port_forward" "this" {
  ip_address_id = cloudstack_ipaddress.service.id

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
  ip_address_id = cloudstack_ipaddress.service.id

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
