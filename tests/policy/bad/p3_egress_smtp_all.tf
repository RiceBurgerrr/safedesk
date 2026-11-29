# 일부러 어긴 코드: NTP(123/udp) 허용 + 전체 프로토콜 허용 → P3 위반 2건 기대
resource "cloudstack_egress_firewall" "this" {
  network_id = "x"

  rule {
    cidr_list = ["192.168.0.0/24"]
    protocol  = "udp"
    ports     = ["53", "123"]
  }

  rule {
    cidr_list = ["192.168.0.0/24"]
    protocol  = "all"
  }
}
