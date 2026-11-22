# 일부러 어긴 코드: SSH 포트포워딩을 db로 직접 → P2 위반 기대
resource "cloudstack_port_forward" "this" {
  ip_address_id = "x"

  forward {
    protocol           = "tcp"
    private_port       = 22
    public_port        = 2223
    virtual_machine_id = cloudstack_instance.vm["db"].id
  }
}
