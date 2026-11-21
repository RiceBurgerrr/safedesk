resource "cloudstack_instance" "vm" {
  for_each = var.vms

  name             = "${each.key}-${var.name_prefix}"
  display_name     = "${each.key}-${var.name_prefix}"
  service_offering = data.cloudstack_service_offering.size[each.value.size].id
  network_id       = cloudstack_network.main.id
  ip_address       = each.value.ip
  template         = data.cloudstack_template.ubuntu.id
  zone             = data.cloudstack_zone.this.name
  root_disk_size   = var.root_disk_size
  expunge          = true

  user_data = local.user_data[each.key]
}
