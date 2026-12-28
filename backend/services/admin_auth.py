import os
import hmac
import time
import base64
import hashlib
import secrets
from typing import Optional
from fastapi import Header, HTTPException

# Sunucu tarafı yönetici doğrulaması:
# Şifre ve imzalama anahtarı Render ortam değişkenlerinden okunur;
# mobil uygulama kaynak kodunda ASLA düz metin şifre tutulmaz.
_DEFAULT_ADMIN_PASS = "ensarakyr23072005"
_TOKEN_TTL_SECONDS = 60 * 60 * 24  # 24 saat


def _get_admin_password() -> str:
    return os.getenv("ADMIN_PASSWORD", _DEFAULT_ADMIN_PASS)


def _get_signing_secret() -> bytes:
    env_secret = os.getenv("ADMIN_TOKEN_SECRET")
    if env_secret:
        return env_secret.encode("utf-8")
    # Ortam değişkeni yoksa şifreden türetilen sabit bir anahtar kullan
    # (Render restart'larında mevcut tokenların bozulmaması için deterministik)
    return hashlib.sha256(f"kamuradar-admin-v1:{_get_admin_password()}".encode("utf-8")).digest()


def verify_password(password: str) -> bool:
    if not password:
        return False
    return hmac.compare_digest(password.strip(), _get_admin_password().strip())


def issue_admin_token() -> dict:
    exp = int(time.time()) + _TOKEN_TTL_SECONDS
    nonce = secrets.token_hex(8)
    payload = f"admin:{exp}:{nonce}".encode("utf-8")
    sig = hmac.new(_get_signing_secret(), payload, hashlib.sha256).hexdigest()
    raw = f"admin:{exp}:{nonce}:{sig}".encode("utf-8")
    token = base64.urlsafe_b64encode(raw).decode("ascii")
    return {"token": token, "expires_at": exp, "expires_in": _TOKEN_TTL_SECONDS}


def verify_admin_token(token: Optional[str]) -> bool:
    if not token:
        return False
    try:
        decoded = base64.urlsafe_b64decode(token.encode("ascii")).decode("utf-8")
        parts = decoded.split(":")
        if len(parts) != 4:
            return False
        role, exp_str, nonce, provided_sig = parts
        if role != "admin":
            return False
        if int(exp_str) < int(time.time()):
            return False
        payload = f"{role}:{exp_str}:{nonce}".encode("utf-8")
        expected_sig = hmac.new(_get_signing_secret(), payload, hashlib.sha256).hexdigest()
        return hmac.compare_digest(provided_sig, expected_sig)
    except Exception:
        return False


def require_admin(x_admin_token: Optional[str] = Header(default=None, alias="X-Admin-Token")) -> bool:
    if not verify_admin_token(x_admin_token):
        raise HTTPException(
            status_code=401,
            detail="Yönetici oturumu geçersiz veya süresi dolmuş. Lütfen yeniden giriş yapın.",
        )
    return True
