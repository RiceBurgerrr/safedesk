# tflint 설정 — Terraform 언어 규칙(recommended + 문서화·명명 규칙)
# CloudStack 전용 tflint 플러그인은 없으므로 provider 규칙은 Trivy·Checkov·Conftest로 보완
plugin "terraform" {
  enabled = true
  preset  = "all"
}

# 예외: 표준 모듈 구조(main.tf 필수) 규칙
# 사유: 홈랩 이전을 위해 "플랫폼 무관(variables·roles) / CloudStack 전용(cs_*.tf)"으로
#       의도적으로 파일을 나눴다. main.tf 하나로 합치면 이 경계가 사라진다. (docs/static-analysis.md)
rule "terraform_standard_module_structure" {
  enabled = false
}
