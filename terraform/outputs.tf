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
  description = "bastion 접속 명령"
  value       = "ssh -p ${var.bastion_public_port} ubuntu@${data.cloudstack_ipaddress.source_nat.ip_address}"
}

output "ssh_via_bastion_example" {
  description = "내부 호스트 접속 예시 (ProxyJump)"
  value       = "ssh -J ubuntu@${data.cloudstack_ipaddress.source_nat.ip_address}:${var.bastion_public_port} ubuntu@${var.vms["db"].ip}"
}

output "admin_token" {
  description = "관리자 API 토큰 — 확인: terraform output -raw admin_token (채팅·캡처 금지)"
  value       = random_password.admin_token.result
  sensitive   = true
}

output "grafana_password" {
  description = "Grafana admin 비밀번호 — 확인: terraform output -raw grafana_password (채팅·캡처 금지)"
  value       = random_password.grafana.result
  sensitive   = true
}
