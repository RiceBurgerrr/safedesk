"""익명성·기밀성 관련 기능 — 이 파일이 보안 요구사항의 핵심."""
import hashlib
import hmac
import secrets

from cryptography.fernet import Fernet

PLAIN_PREFIX = b"plain:"  # 암호화 off 실험 시 저장 형식 표시


def ip_hash(ip: str, salt: bytes) -> str:
    """원본 IP는 저장하지 않는다. 비밀 솔트로 HMAC-SHA256 → 같은 IP는 같은 값(악용 추적·레이트 리밋)이지만
    솔트 없이는 IP로 되돌릴 수 없다(IPv4 전수 대입 방지)."""
    return hmac.new(salt, ip.encode(), hashlib.sha256).hexdigest()[:32]


def new_receipt() -> str:
    """접수번호: 추측 불가한 난수 (조회는 이 번호를 아는 사람만)."""
    return secrets.token_urlsafe(12)


class Cipher:
    def __init__(self, key: str, enabled: bool = True) -> None:
        self.enabled = enabled
        self._f = Fernet(key.encode())

    def encrypt(self, text: str) -> bytes:
        data = text.encode()
        return self._f.encrypt(data) if self.enabled else PLAIN_PREFIX + data

    def decrypt(self, blob: bytes) -> str:
        blob = bytes(blob)
        if blob.startswith(PLAIN_PREFIX):
            return blob[len(PLAIN_PREFIX):].decode()
        return self._f.decrypt(blob).decode()
