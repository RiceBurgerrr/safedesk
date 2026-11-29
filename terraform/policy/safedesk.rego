# SafeDesk 사용자 정의 정책 (Conftest / OPA Rego v1)
#
# 상용 정적분석(Trivy·Checkov)은 CloudStack 규칙이 거의 없어(docs/static-analysis.md 3절)
# 이 인프라의 보안 요구사항을 직접 정책으로 검사한다.
#
# 실행: conftest test --combine --parser hcl2 -p terraform/policy terraform/*.tf
#   --combine: 모든 .tf를 한 입력으로 합쳐 variables.tf 기본값까지 함께 본다.
#   입력 형태: [{ "path": "...", "contents": { resource, variable, ... } }, ...]
package main

import rego.v1

# ---------------------------------------------------------------------------
# 공통 헬퍼
# ---------------------------------------------------------------------------

# 특정 타입의 모든 리소스 블록
blocks(rtype) := [b |
	some f in input
	some _name, bs in f.contents.resource[rtype]
	some b in bs
]

# "${var.NAME}" 형태면 NAME 반환
var_name(s) := name if {
	startswith(s, "${var.")
	endswith(s, "}")
	name := trim_suffix(trim_prefix(s, "${var."), "}")
}

# 변수 기본값
var_default(name) := d if {
	some f in input
	some v in f.contents.variable[name]
	d := v.default
}

# CIDR 값 해석: 리터럴이면 그대로, 변수면 기본값
resolve_cidr(c) := c if not var_name(c)

resolve_cidr(c) := var_default(var_name(c))

world_open(rule) if {
	some c in rule.cidr_list
	resolve_cidr(c) == "0.0.0.0/0"
}

# ---------------------------------------------------------------------------
# P1. 서비스 포트(80·443) 외에는 0.0.0.0/0 에 열지 않는다
#     근거: 관리 SSH는 VPN SNAT 주소에서만 (docs/network.md E3)
#     값을 알 수 없는 포트(변수·함수)도 관리 포트로 간주해 보수적으로 판단
# ---------------------------------------------------------------------------
web_ports := {"80", "443"}

deny contains msg if {
	some b in blocks("cloudstack_firewall")
	some rule in b.rule
	world_open(rule)
	some p in rule.ports
	not p in web_ports
	msg := sprintf("[P1] 인바운드 방화벽: 포트 %v 가 0.0.0.0/0 에 열려 있음 (서비스 포트 80/443만 전체 허용 가능)", [p])
}

# ---------------------------------------------------------------------------
# P2. SSH(사설 22) 포트포워딩은 bastion으로만
#     근거: 관리 접근 경로 단일화, 다른 호스트 22번은 bastion에서만 (11/29 bastion을 mon에서 분리)
# ---------------------------------------------------------------------------
deny contains msg if {
	some b in blocks("cloudstack_port_forward")
	some fwd in b.forward
	to_number(fwd.private_port) == 22
	not contains(fwd.virtual_machine_id, `vm["bastion"]`)
	msg := sprintf("[P2] 포트포워딩: SSH(22)가 bastion이 아닌 %v 로 전달됨", [fwd.virtual_machine_id])
}

# ---------------------------------------------------------------------------
# P3. egress는 허용 목록만: tcp 80·443, udp 53·123
#     근거: egress 최소화. NTP(123/udp)는 7일 drift 실측 후 허용(11/29, docs/network.md 5절)
#     — 허용 목록 변경은 근거 문서와 함께 이 파일을 고쳐야만 가능(정책 변경 이력이 git에 남음)
# ---------------------------------------------------------------------------
egress_allow := {
	"tcp": {"80", "443"},
	"udp": {"53", "123"},
}

deny contains msg if {
	some b in blocks("cloudstack_egress_firewall")
	some rule in b.rule
	not egress_allow[rule.protocol]
	msg := sprintf("[P3] egress: 프로토콜 %v 는 허용되지 않음 (tcp/udp 허용 목록만)", [rule.protocol])
}

deny contains msg if {
	some b in blocks("cloudstack_egress_firewall")
	some rule in b.rule
	allowed := egress_allow[rule.protocol]
	some p in rule.ports
	not p in allowed
	msg := sprintf("[P3] egress: %v/%v 는 허용 목록 밖", [p, rule.protocol])
}
