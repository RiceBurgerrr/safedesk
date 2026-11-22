# 일부러 어긴 코드: 관리 SSH를 0.0.0.0/0 에 연다 → P1 위반 기대
variable "admin_source_cidr" {
  default = "0.0.0.0/0"
}

resource "cloudstack_firewall" "ingress" {
  ip_address_id = "x"

  rule {
    cidr_list = [var.admin_source_cidr]
    protocol  = "tcp"
    ports     = ["2222"]
  }
}
