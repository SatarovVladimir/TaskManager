"""Registration and login endpoints."""

import secrets

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import get_current_user
from app.models import GroupMember, User, WorkGroup
from app.schemas import AuthOut, PasswordChange, UserCreate, UserLogin, UserOut, UserProfileUpdate
from app.security import create_access_token, hash_password, verify_password


router = APIRouter()


def _auth_response(user: User) -> dict:
    return {"access_token": create_access_token(user.id), "token_type": "bearer", "user": user}


@router.post("/register", response_model=AuthOut, status_code=status.HTTP_201_CREATED)
def register(payload: UserCreate, db: Session = Depends(get_db)):
    email = str(payload.email).lower()
    if db.query(User).filter_by(email=email).first():
        raise HTTPException(status_code=409, detail="Email is already registered")
    user = User(
        public_id=f"USR-{secrets.token_hex(4).upper()}",
        name=payload.name.strip(),
        email=email,
        password_hash=hash_password(payload.password),
    )
    db.add(user)
    db.flush()
    if payload.initial_group_name and payload.initial_group_name.strip():
        group = WorkGroup(name=payload.initial_group_name.strip(), created_by_id=user.id)
        db.add(group)
        db.flush()
        db.add(GroupMember(group_id=group.id, user_id=user.id, is_admin=True))
    db.commit()
    db.refresh(user)
    return _auth_response(user)


@router.post("/login", response_model=AuthOut)
def login(payload: UserLogin, db: Session = Depends(get_db)):
    user = db.query(User).filter_by(email=str(payload.email).lower()).first()
    if user is None or not verify_password(payload.password, user.password_hash):
        raise HTTPException(status_code=401, detail="Email or password is incorrect")
    return _auth_response(user)


@router.get("/me", response_model=UserOut)
def current_user(user: User = Depends(get_current_user)):
    return user


@router.patch("/me", response_model=UserOut)
def update_profile(
    payload: UserProfileUpdate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    email = str(payload.email).lower()
    duplicate = db.query(User).filter(User.email == email, User.id != user.id).first()
    if duplicate:
        raise HTTPException(status_code=409, detail="Email is already registered")
    user.name = payload.name.strip()
    user.email = email
    user.work_emails = [str(email_value).lower() for email_value in payload.work_emails]
    user.phone = payload.phone.strip() if payload.phone else None
    user.position = payload.position.strip() if payload.position else None
    user.department = payload.department.strip() if payload.department else None
    db.commit()
    db.refresh(user)
    return user


@router.get("/users/{public_id}", response_model=UserOut)
def get_public_profile(public_id: str, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
	target = db.query(User).filter_by(public_id=public_id.upper()).first()
	if target is None:
		raise HTTPException(status_code=404, detail="User not found")
	return target


@router.post("/me/password", status_code=status.HTTP_204_NO_CONTENT)
def change_password(
    payload: PasswordChange,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    if not verify_password(payload.old_password, user.password_hash):
        raise HTTPException(status_code=400, detail="Current password is incorrect")
    user.password_hash = hash_password(payload.new_password)
    db.commit()