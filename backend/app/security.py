"""Password hashing and signed access-token helpers."""

import os
from datetime import datetime, timedelta, timezone

import jwt
from pwdlib import PasswordHash


_password_hash = PasswordHash.recommended()
_secret_key = os.getenv("SECRET_KEY", "local-development-only-change-before-deploy")
_algorithm = "HS256"


def hash_password(password: str) -> str:
    return _password_hash.hash(password)


def verify_password(password: str, hashed_password: str) -> bool:
    return _password_hash.verify(password, hashed_password)


def create_access_token(user_id: int) -> str:
    expires_at = datetime.now(timezone.utc) + timedelta(hours=12)
    return jwt.encode({"sub": str(user_id), "exp": expires_at}, _secret_key, algorithm=_algorithm)


def decode_access_token(token: str) -> int:
    payload = jwt.decode(token, _secret_key, algorithms=[_algorithm])
    return int(payload["sub"])