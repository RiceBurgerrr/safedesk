# 에이전트 작업 규칙 (SafeDesk)

docs/ai-guidelines.md가 상위 규칙이다. 요약:

- 우선순위: 보안·규제 > 가용성 > 성능. 설계 판단이 갈리면 이 순서로 결정한다.
- Solid Cloud 한도(인스턴스 8, vCPU 8, 메모리 16GiB, 스토리지 120GiB)를 넘는 설계를 제안하지 않는다. 한도는 콘솔 값 기준이며 실습 자료 값을 가정하지 않는다.
- provider 속성은 cloudstack provider 문서에 있는 것만 쓴다. 확신 없으면 "확인 필요"로 표시한다.
- 시크릿·실제 tfvars·tfstate·실제 IP를 파일에 쓰지 않는다. 예시는 `*.example`에만.
- 민감 데이터(신고 내용)는 캐시하지 않는다. IP는 솔트 해시로만 저장한다.
- apply/destroy는 실행하지 않는다. 산출물은 docs/ai-guidelines.md 5절 통과 조건을 거친다.
