"""Shared authentication and authorization dependencies."""

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.database import get_db
from app.models import GroupMember, Project, ProjectMember, Role, User
from app.security import decode_access_token


bearer_scheme = HTTPBearer(auto_error=False)


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    db: Session = Depends(get_db),
) -> User:
    if credentials is None:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Authentication required")
    try:
        user_id = decode_access_token(credentials.credentials)
    except Exception as error:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid or expired token") from error
    user = db.get(User, user_id)
    if user is None:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="User no longer exists")
    return user


def require_group_member(db: Session, group_id: int, user_id: int) -> GroupMember:
    member = db.query(GroupMember).filter_by(group_id=group_id, user_id=user_id).first()
    if member is None:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Group membership required")
    return member


def require_group_admin(db: Session, group_id: int, user_id: int) -> GroupMember:
    member = require_group_member(db, group_id, user_id)
    if not member.is_admin:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Group administrator required")
    return member


def require_project_access(db: Session, project_id: int, user_id: int) -> tuple[Project, GroupMember]:
    project = db.get(Project, project_id)
    if project is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Project not found")
    group_member = require_group_member(db, project.group_id, user_id)
    is_project_member = db.query(ProjectMember).filter_by(project_id=project_id, user_id=user_id).first()
    if not group_member.is_admin and is_project_member is None:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Project membership required")
    return project, group_member


def require_task_permission(db: Session, member: GroupMember, permission: str) -> None:
    if member.is_admin:
        return
    role = db.get(Role, member.role_id) if member.role_id is not None else None
    if role is None or permission not in role.permissions:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail=f"Missing permission: {permission}")