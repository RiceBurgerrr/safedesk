# 역할별 호스트 방화벽(ufw) 규칙과 cloud-init — 플랫폼과 무관한 정의.
# 기준 문서: docs/network.md 2절. 표를 바꾸면 여기도 같이 바꾼다.

locals {
  ip = { for name, vm in var.vms : name => vm.ip }

  # ufw 규칙 (default deny incoming 위에 허용만 추가)
  # 관리 SSH: 외부 → bastion(VPN SNAT 주소만) → 각 호스트(bastion에서만)
  # 모니터링: mon → 각 호스트 exporter / 각 호스트 → mon:3100(로그)
  ssh_from_bastion = "allow proto tcp from ${local.ip.bastion} to any port 22"
  node_exp         = "allow proto tcp from ${local.ip.mon} to any port 9100"

  ufw_rules = {
    bastion = [
      "allow proto tcp from ${var.admin_source_cidr} to any port 22",
      local.node_exp,
    ]
    lb = [
      "allow proto tcp from any to any port 80,443",
      local.ssh_from_bastion,
      "allow proto tcp from ${local.ip.mon} to any port 9100,9113",
    ]
    web01 = [
      "allow proto tcp from ${local.ip.lb} to any port 8000",
      "allow proto tcp from ${local.ip.mon} to any port 8000",
      local.ssh_from_bastion,
      local.node_exp,
    ]
    web02 = [
      "allow proto tcp from ${local.ip.lb} to any port 8000",
      "allow proto tcp from ${local.ip.mon} to any port 8000",
      local.ssh_from_bastion,
      local.node_exp,
    ]
    db = [
      "allow proto tcp from ${local.ip.web01} to any port 5432",
      "allow proto tcp from ${local.ip.web02} to any port 5432",
      local.ssh_from_bastion,
      "allow proto tcp from ${local.ip.mon} to any port 22", # 15분 백업 pull (mon → db pg_dump)
      "allow proto tcp from ${local.ip.mon} to any port 9100,9187",
    ]
    cache = [
      "allow proto tcp from ${local.ip.web01} to any port 6379",
      "allow proto tcp from ${local.ip.web02} to any port 6379",
      local.ssh_from_bastion,
      "allow proto tcp from ${local.ip.mon} to any port 9100,9121",
    ]
    mon = concat(
      [local.ssh_from_bastion],
      [for name, addr in local.ip : "allow proto tcp from ${addr} to any port 3100" if name != "mon"],
      ["allow proto udp from ${var.network_cidr} to any port 123"], # 내부 NTP 서버
    )
  }

  # 호스트 egress 허용 목록 (S4 개선, 12/10) — ufw default deny outgoing 위에 허용만 추가
  #   공통: DNS·DHCP(임대 갱신 — 막으면 IP를 잃음)·80(Ubuntu 보안 업데이트, 서명 검증)
  #   443: 구축 단계(apt·pip·Grafana 저장소·k6)에만 열고 cloud-init 마지막에 삭제 (egress_lockdown)
  #   NTP A안(docs/network.md 5절): 외부 123은 mon만, 나머지는 mon만
  #   내부: 역할 간 통신 표(docs/network.md 2절)의 반대 방향을 그대로 옮김
  out_common = [
    "allow out proto udp to any port 53",
    "allow out proto tcp to any port 53",
    "allow out proto udp to any port 67",
    "allow out proto tcp to any port 80",
    "allow out proto tcp to any port 443",
  ]
  out_to_mon = [
    "allow out proto udp to ${local.ip.mon} port 123",
    "allow out proto tcp to ${local.ip.mon} port 3100",
  ]
  out_role = {
    bastion = concat(
      [for name, addr in local.ip : "allow out proto tcp to ${addr} port 22" if name != "bastion"],
      ["allow out proto tcp to ${local.ip.lb} port 80,443"], # k6 부하 테스트
    )
    lb    = ["allow out proto tcp to ${local.ip.web01} port 8000", "allow out proto tcp to ${local.ip.web02} port 8000"]
    web01 = ["allow out proto tcp to ${local.ip.db} port 5432", "allow out proto tcp to ${local.ip.cache} port 6379"]
    web02 = ["allow out proto tcp to ${local.ip.db} port 5432", "allow out proto tcp to ${local.ip.cache} port 6379"]
    db    = []
    cache = []
    mon = concat(
      ["allow out proto udp to any port 123"], # 외부 NTP는 mon만
      [for name, addr in local.ip : "allow out proto tcp to ${addr} port 9100" if name != "mon"],
      [
        "allow out proto tcp to ${local.ip.lb} port 9113",
        "allow out proto tcp to ${local.ip.db} port 9187",
        "allow out proto tcp to ${local.ip.db} port 22", # 15분 백업 pull
        "allow out proto tcp to ${local.ip.cache} port 9121",
        "allow out proto tcp to ${local.ip.web01} port 8000",
        "allow out proto tcp to ${local.ip.web02} port 8000",
      ],
    )
  }
  ufw_out_rules = {
    for name, _ in var.vms : name => concat(local.out_common, name == "mon" ? [] : local.out_to_mon, local.out_role[name])
  }
  egress_lockdown = ["delete allow out proto tcp to any port 443"]

  # ---------------------------------------------------------------------------
  # 역할별 서비스 (cloud-init 으로 설치까지 → destroy/apply 한 번에 서비스까지 재현)
  # ---------------------------------------------------------------------------
  role = { for name, _ in var.vms : name => (startswith(name, "web") ? "web" : name) }

  role_packages = {
    bastion = []
    lb      = ["nginx", "openssl"]
    web     = ["python3-venv"]
    db      = ["postgresql"]
    cache   = ["redis-server"]
    mon     = ["bc", "prometheus", "prometheus-alertmanager"]
  }

  roles_dir = "${path.module}/templates/roles"
  app_dir   = "${path.module}/../app"

  # 앱 코드는 user_data 에 압축해 넣는다 (레포 비공개여도 배포 가능, Terraform 코드와 앱 버전이 함께 고정)
  app_files = [
    # 중괄호 패턴({a,b})은 Windows에서 경로 구분자(\\)와 섞여 glob 문법 에러 → 패턴을 나눠 합친다 (ai-log #09)
    for f in sort(concat(tolist(fileset(local.app_dir, "requirements.txt")), tolist(fileset(local.app_dir, "safedesk/*.py")))) : {
      path        = "/opt/safedesk/app/${f}"
      permissions = "0644"
      content     = base64gzip(file("${local.app_dir}/${f}"))
    }
  ]


  # 로그 수집 (Alloy → mon Loki). 공통: SSH 접근(관리자 접근 기록 1년 보관), ufw 차단 기록(S4)
  log_targets_common = [
    { path = "/var/log/auth.log", job = "auth" },
    { path = "/var/log/ufw.log", job = "ufw" },
  ]
  log_targets_role = {
    bastion = []
    lb      = [{ path = "/var/log/nginx/safedesk_access.log", job = "nginx" }]
    web     = [{ path = "/var/log/safedesk/app.log", job = "safedesk-app" }]
    db      = [{ path = "/var/log/postgresql/*.log", job = "postgresql" }]
    cache   = [{ path = "/var/log/redis/redis-server.log", job = "redis" }]
    mon     = [{ path = "/var/log/safedesk/backup.log", job = "backup" }]
  }

  agent_files = {
    for name, _ in var.vms : name => [
      {
        path        = "/opt/safedesk/config.alloy"
        permissions = "0644"
        content = base64gzip(templatefile("${local.roles_dir}/config.alloy.tftpl", {
          host    = name
          mon_ip  = name == "mon" ? "127.0.0.1" : local.ip.mon
          targets = concat(local.log_targets_common, local.log_targets_role[local.role[name]])
        }))
      },
      { path = "/opt/safedesk/agent.sh", permissions = "0700", content = base64gzip(file("${local.roles_dir}/agent-setup.sh")) },
    ]
  }

  mon_stage = "/opt/safedesk/mon"
  mon_files = [
    {
      path        = "${local.mon_stage}/prometheus.yml"
      permissions = "0644"
      content = base64gzip(templatefile("${local.roles_dir}/mon/prometheus.yml.tftpl", {
        hosts = local.ip, web01_ip = local.ip.web01, web02_ip = local.ip.web02
      }))
    },
    { path = "${local.mon_stage}/alerts.yml", permissions = "0644", content = base64gzip(file("${local.roles_dir}/mon/alerts.yml")) },
    { path = "${local.mon_stage}/alertmanager.yml", permissions = "0644", content = base64gzip(file("${local.roles_dir}/mon/alertmanager.yml")) },
    { path = "${local.mon_stage}/loki.yml", permissions = "0644", content = base64gzip(file("${local.roles_dir}/mon/loki.yml")) },
    { path = "${local.mon_stage}/loki-rules.yml", permissions = "0644", content = base64gzip(file("${local.roles_dir}/mon/loki-rules.yml")) },
    { path = "${local.mon_stage}/grafana-datasources.yml", permissions = "0644", content = base64gzip(file("${local.roles_dir}/mon/grafana-datasources.yml")) },
    { path = "${local.mon_stage}/grafana-dashboards.yml", permissions = "0644", content = base64gzip(file("${local.roles_dir}/mon/grafana-dashboards.yml")) },
    { path = "${local.mon_stage}/dashboard-safedesk.json", permissions = "0644", content = base64gzip(file("${local.roles_dir}/mon/dashboard-safedesk.json")) },
    { path = "${local.mon_stage}/grafana.env", permissions = "0600", content = base64gzip(templatefile("${local.roles_dir}/mon/grafana.env.tftpl", { grafana_password = random_password.grafana.result })) },
  ]

  # 노드별 파일 — 각 VM에는 그 역할에 필요한 시크릿만 들어간다
  node_files = {
    for name, _ in var.vms : name => (
      local.role[name] == "web" ? concat(local.app_files, [
        {
          path        = "/etc/safedesk/app.env"
          permissions = "0600"
          content = base64gzip(templatefile("${local.roles_dir}/app.env.tftpl", {
            db_password    = random_password.db.result
            redis_password = random_password.redis.result
            enc_key        = local.enc_key
            ip_salt        = random_password.ip_salt.result
            admin_token    = random_password.admin_token.result
            db_ip          = local.ip.db
            cache_ip       = local.ip.cache
            lb_ip          = local.ip.lb
            node           = name
          }))
        },
        { path = "/etc/systemd/system/safedesk.service", permissions = "0644", content = base64gzip(file("${local.roles_dir}/safedesk.service")) },
        { path = "/opt/safedesk/setup.sh", permissions = "0700", content = base64gzip(file("${local.roles_dir}/web-setup.sh")) },
      ]) :
      local.role[name] == "lb" ? [
        {
          path        = "/etc/nginx/sites-available/safedesk"
          permissions = "0644"
          content     = base64gzip(templatefile("${local.roles_dir}/nginx.conf.tftpl", { web01_ip = local.ip.web01, web02_ip = local.ip.web02, network_cidr = var.network_cidr }))
        },
        { path = "/opt/safedesk/setup.sh", permissions = "0700", content = base64gzip(file("${local.roles_dir}/lb-setup.sh")) },
      ] :
      local.role[name] == "db" ? [
        {
          path        = "/opt/safedesk/setup.sh"
          permissions = "0700"
          content = base64gzip(templatefile("${local.roles_dir}/db-setup.sh.tftpl", {
            db_ip = local.ip.db, web01_ip = local.ip.web01, web02_ip = local.ip.web02, db_password = random_password.db.result
          }))
        },
      ] :
      local.role[name] == "cache" ? [
        {
          path        = "/etc/redis/safedesk.conf"
          permissions = "0640"
          content     = base64gzip(templatefile("${local.roles_dir}/redis-safedesk.conf.tftpl", { cache_ip = local.ip.cache, redis_password = random_password.redis.result }))
        },
        { path = "/opt/safedesk/setup.sh", permissions = "0700", content = base64gzip(file("${local.roles_dir}/cache-setup.sh")) },
      ] :
      local.role[name] == "bastion" ? [
        { path = "/opt/safedesk/k6/load.js", permissions = "0644", content = base64gzip(file("${path.module}/../tests/k6/load.js")) },
        { path = "/opt/safedesk/setup.sh", permissions = "0700", content = base64gzip(file("${local.roles_dir}/bastion-setup.sh")) },
      ] :
      local.role[name] == "mon" ? concat(local.mon_files, [
        { path = "/etc/safedesk/backup_key", permissions = "0600", content = base64gzip(tls_private_key.backup.private_key_openssh) },
        { path = "/usr/local/bin/safedesk-backup.sh", permissions = "0755", content = base64gzip(templatefile("${local.roles_dir}/safedesk-backup.sh.tftpl", { db_ip = local.ip.db })) },
        { path = "/opt/safedesk/setup.sh", permissions = "0700", content = base64gzip(file("${local.roles_dir}/mon-setup.sh")) },
      ]) : []
    )
  }

  # db: mon 의 백업 키는 pg_dump 한 명령만, mon 주소에서만 허용
  backup_authorized_key = join(",", [
    "command=\"sudo -n -u postgres pg_dump -Fc safedesk\"",
    "from=\"${local.ip.mon}\"",
    "no-pty", "no-port-forwarding", "no-agent-forwarding", "no-X11-forwarding",
  ])
  extra_ssh_keys = {
    for name, _ in var.vms : name => name == "db" ? ["${local.backup_authorized_key} ${trimspace(tls_private_key.backup.public_key_openssh)} backup@mon"] : []
  }

  user_data = {
    for name, vm in var.vms : name => templatefile("${path.module}/templates/base.cloudinit.tftpl", {
      hostname        = name
      ssh_keys        = concat(var.ssh_public_keys, local.extra_ssh_keys[name])
      ufw_rules       = local.ufw_rules[name]
      ufw_out_rules   = local.ufw_out_rules[name]
      egress_lockdown = local.egress_lockdown
      ntp_server      = name == "mon"
      ntp_upstream    = local.ip.mon
      network_cidr    = var.network_cidr
      extra_packages  = local.role_packages[local.role[name]]
      extra_files     = concat(local.node_files[name], local.agent_files[name])
      run_setup       = length(local.node_files[name]) > 0
      clock_offset    = file("${local.roles_dir}/clock-offset.sh")
    })
  }
}
