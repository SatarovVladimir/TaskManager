"""Project creation and project-membership endpoints."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import get_current_user, require_group_admin, require_group_member, require_project_access
from app.models import GroupMember, Project, ProjectMember, User, WorkGroup
from app.notifications import add_notification
from app.schemas import ProjectCreate, ProjectMemberCreate


router = APIRouter()


def _project_out(db: Session, project: Project, user_id: int) -> dict:
    membership = db.query(ProjectMember).filter_by(project_id=project.id, user_id=user_id).first()
    group_member = db.query(GroupMember).filter_by(group_id=project.group_id, user_id=user_id).first()
    return {
        "id": project.id,
        "group_id": project.group_id,
        "name": project.name,
        "description": project.description,
        "is_member": bool(membership) or bool(group_member and group_member.is_admin),
    }


def _project_member_out(db: Session, membership: ProjectMember) -> dict:
    user = db.get(User, membership.user_id)
    return {"user_id": user.public_id, "name": user.name, "email": user.email}


@router.get("/groups/{group_id}/projects")
def list_projects(group_id: int, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    require_group_member(db, group_id, user.id)
    projects = db.query(Project).filter_by(group_id=group_id).order_by(Project.created_at.desc()).all()
    return [_project_out(db, project, user.id) for project in projects]


@router.post("/groups/{group_id}/projects", status_code=status.HTTP_201_CREATED)
def create_project(
    group_id: int,
    payload: ProjectCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    require_group_admin(db, group_id, user.id)
    project = Project(group_id=group_id, name=payload.name.strip(), description=payload.description.strip(), created_by_id=user.id)
    db.add(project)
    db.flush()
    db.add(ProjectMember(project_id=project.id, user_id=user.id))
    try:
        db.commit()
    except Exception as error:
        db.rollback()
        raise HTTPException(status_code=409, detail="Project name already exists in this group") from error
    db.refresh(project)
    return _project_out(db, project, user.id)


@router.get("/projects/{project_id}/members")
def list_project_members(project_id: int, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    require_project_access(db, project_id, user.id)
    members = db.query(ProjectMember).filter_by(project_id=project_id).order_by(ProjectMember.added_at).all()
    return [_project_member_out(db, member) for member in members]


@router.post("/projects/{project_id}/members", status_code=status.HTTP_201_CREATED)
def add_project_member(
    project_id: int,
    payload: ProjectMemberCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    project = db.get(Project, project_id)
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found")
    require_group_admin(db, project.group_id, user.id)
    target = db.query(User).filter_by(public_id=payload.user_id.upper()).first()
    if target is None or db.query(GroupMember).filter_by(group_id=project.group_id, user_id=target.id).first() is None:
        raise HTTPException(status_code=404, detail="User is not a member of this group")
    if db.query(ProjectMember).filter_by(project_id=project_id, user_id=target.id).first():
        raise HTTPException(status_code=409, detail="User is already in this project")
    membership = ProjectMember(project_id=project_id, user_id=target.id)
    db.add(membership)
    project = db.get(Project, project_id)
    add_notification(
        db,
        target.id,
        "project_added",
        "Вас добавили в проект",
        f"Вы добавлены в проект «{project.name}».",
        {"project_id": project.id, "group_id": project.group_id},
    )
    db.commit()
    return _project_member_out(db, membership)


@router.delete("/projects/{project_id}/members/{user_public_id}", status_code=status.HTTP_204_NO_CONTENT)
def remove_project_member(
    project_id: int,
    user_public_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    project = db.get(Project, project_id)
    if project is None:
        raise HTTPException(status_code=404, detail="Project not found")
    require_group_admin(db, project.group_id, user.id)
    target = db.query(User).filter_by(public_id=user_public_id).first()
    membership = db.query(ProjectMember).filter_by(project_id=project_id, user_id=target.id if target else -1).first()
    if membership is None:
        raise HTTPException(status_code=404, detail="Project member not found")
    if membership.user_id == project.created_by_id:
        raise HTTPException(status_code=400, detail="Project creator cannot be removed")
    db.delete(membership)
    db.commit()