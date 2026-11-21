resource "cloudstack_network" "main" {
  name             = "safedesk-${var.name_prefix}-net"
  display_text     = "SafeDesk isolated network"
  cidr             = var.network_cidr
  network_offering = var.network_offering
  zone             = data.cloudstack_zone.this.name
}
