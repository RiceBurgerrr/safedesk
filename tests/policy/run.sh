#!/usr/bin/env bash
# 정책 자체를 검증: 실제 코드는 통과, 일부러 어긴 코드는 기대한 정책에 걸려야 한다
set -u
cd "$(dirname "$0")/../.."
P=terraform/policy
fail=0

echo "== 실제 코드 (통과 기대)"
if conftest test --no-color --combine --parser hcl2 -p "$P" terraform/*.tf; then echo "OK"; else echo "FAIL: 실제 코드가 정책 위반"; fail=1; fi

expect() {  # $1=파일 $2=기대 정책 태그 $3=기대 위반 수
  out=$(conftest test --no-color --combine --parser hcl2 -p "$P" "$1" 2>&1); rc=$?
  n=$(grep -c "\[$2\]" <<<"$out")
  echo "== $1 (기대: $2 위반 $3건)"; echo "$out" | grep FAIL
  if [ $rc -ne 0 ] && [ "$n" -eq "$3" ]; then echo "OK"; else echo "FAIL: rc=$rc, $2 위반 ${n}건"; fail=1; fi
}
expect tests/policy/bad/p1_ssh_world.tf      P1 1
expect tests/policy/bad/p2_ssh_to_db.tf      P2 1
expect tests/policy/bad/p3_egress_smtp_all.tf P3 2

exit $fail
