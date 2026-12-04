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

  # NTP (docs/network.md 5절, 11/29 결정 A안):
  #   외부 NTP는 mon만. 나머지는 mon을 시간 서버로 쓰고, 외부 123/udp는 호스트에서 차단.
  #   (CloudStack egress는 네트워크 단위라 123/udp를 열면 모든 VM에 열린다 → ufw outgoing으로 좁힘)
  ufw_out_rules = {
    for name, _ in var.vms : name => name == "mon" ? [] : [
      "allow out proto udp to ${local.ip.mon} port 123",
      "deny out proto udp to any port 123",
    ]
  }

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
    mon     = ["bc"]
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
          content     = base64gzip(templatefile("${local.roles_dir}/nginx.conf.tftpl", { web01_ip = local.ip.web01, web02_ip = local.ip.web02 }))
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
      local.role[name] == "mon" ? [
        { path = "/etc/safedesk/backup_key", permissions = "0600", content = base64gzip(tls_private_key.backup.private_key_openssh) },
        { path = "/usr/local/bin/safedesk-backup.sh", permissions = "0755", content = base64gzip(templatefile("${local.roles_dir}/safedesk-backup.sh.tftpl", { db_ip = local.ip.db })) },
        { path = "/opt/safedesk/setup.sh", permissions = "0700", content = base64gzip(file("${local.roles_dir}/mon-setup.sh")) },
      ] : []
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
      hostname       = name
      ssh_keys       = concat(var.ssh_public_keys, local.extra_ssh_keys[name])
      ufw_rules      = local.ufw_rules[name]
      ufw_out_rules  = local.ufw_out_rules[name]
      ntp_server     = name == "mon"
      ntp_upstream   = local.ip.mon
      network_cidr   = var.network_cidr
      extra_packages = local.role_packages[local.role[name]]
      extra_files    = local.node_files[name]
      run_setup      = length(local.node_files[name]) > 0
    })
  }
}
