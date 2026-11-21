output "public_ip" {
  description = "가상 라우터 공인 IP (서비스·bastion 진입점)"
  value       = data.cloudstack_ipaddress.source_nat.ip_address
}

output "private_ips" {
  description = "역할별 사설 IP"
  value       = { for name, vm in cloudstack_instance.vm : name => vm.ip_address }
}

output "service_url" {
  description = "서비스 주소"
  value       = "https://${data.cloudstack_ipaddress.source_nat.ip_address}"
}

output "ssh_bastion" {
  description = "bastion(mon) 접속 명령"
  value       = "ssh -p ${var.bastion_public_port} ubuntu@${data.cloudstack_ipaddress.source_nat.ip_address}"
}

output "ssh_via_bastion_example" {
  description = "내부 호스트 접속 예시 (ProxyJump)"
  value       = "ssh -J ubuntu@${data.cloudstack_ipaddress.source_nat.ip_address}:${var.bastion_public_port} ubuntu@${var.vms["db"].ip}"
}
