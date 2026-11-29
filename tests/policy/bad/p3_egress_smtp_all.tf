# 일부러 어긴 코드: 허용 목록 밖 포트(SMTP 25/tcp) + 전체 프로토콜 허용 → P3 위반 2건 기대
# (11/29 NTP 123/udp는 허용 목록에 추가됨 — 이전 버전 fixture는 123을 위반 예시로 썼음)
resource "cloudstack_egress_firewall" "this" {
  network_id = "x"

  rule {
    cidr_list = ["192.168.0.0/24"]
    protocol  = "tcp"
    ports     = ["443", "25"]
  }

  rule {
    cidr_list = ["192.168.0.0/24"]
    protocol  = "all"
  }
}
