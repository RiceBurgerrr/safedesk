"""설정 — 전부 환경변수(/etc/safedesk/app.env, 권한 0600)에서 읽는다. 코드·레포에 시크릿 없음."""
import os


def _req(name: str) -> str:
    v = os.environ.get(name, "")
    if not v:
        raise RuntimeError(f"필수 환경변수 {name} 없음")
    return v


class Settings:
    def __init__(self) -> None:
        self.database_url = _req("SAFEDESK_DATABASE_URL")       # postgresql://safedesk:****@db:5432/safedesk
        self.redis_url = _req("SAFEDESK_REDIS_URL")             # redis://:****@cache:6379/0
        self.enc_key = _req("SAFEDESK_ENC_KEY")                 # Fernet 키 (신고 본문 암호화)
        self.ip_salt = _req("SAFEDESK_IP_SALT").encode()        # IP 해시용 비밀 솔트
        self.admin_token = _req("SAFEDESK_ADMIN_TOKEN")         # 관리자 API 토큰
        # 암호화 on/off — 보안 vs 성능(p95) 비교 실험용. 운영 기본값은 on
        self.encryption_enabled = os.environ.get("SAFEDESK_ENCRYPTION", "on") != "off"
        # lb 주소: 이 주소에서 온 요청만 X-Real-IP 를 신뢰
        self.trusted_proxy = os.environ.get("SAFEDESK_TRUSTED_PROXY", "192.168.0.10")
        self.node = os.environ.get("SAFEDESK_NODE", os.uname().nodename)
        self.log_path = os.environ.get("SAFEDESK_LOG", "/var/log/safedesk/app.log")
        self.rate_limit_per_min = int(os.environ.get("SAFEDESK_RATE_LIMIT", "10"))
