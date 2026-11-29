"""JSON 구조화 로그 → 파일 → promtail → Loki.
금지: 신고 본문, 원본 IP, 토큰. 허용: ip_hash, 경로, 상태코드, 지연, 노드."""
import json
import logging
import os
import time


class JsonFormatter(logging.Formatter):
    def format(self, record: logging.LogRecord) -> str:
        out = {
            "ts": time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(record.created)) + f".{int(record.msecs):03d}Z",
            "level": record.levelname.lower(),
            "event": record.getMessage(),
        }
        out.update(getattr(record, "fields", {}))
        return json.dumps(out, ensure_ascii=False)


def setup(path: str) -> logging.Logger:
    log = logging.getLogger("safedesk")
    log.setLevel(logging.INFO)
    log.propagate = False
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        h: logging.Handler = logging.FileHandler(path)
    except OSError:
        h = logging.StreamHandler()
    h.setFormatter(JsonFormatter())
    log.addHandler(h)
    return log


def event(log: logging.Logger, name: str, level: int = logging.INFO, **fields) -> None:
    log.log(level, name, extra={"fields": fields})
