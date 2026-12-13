from datetime import datetime, timezone

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import or_
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import get_current_user, require_project_access, require_task_permission
from app.models import ProjectMember, Task, TaskMessage, User
from app.notifications import add_notification
from app.schemas import TaskCreate, TaskMessageCreate, TaskReview, TaskUpdate

router = APIRouter()


def _task_out(db: Session, task: Task, current_user_id: int) -> dict:
    creator = db.get(User, task.created_by_id)
    assignee = db.get(User, task.assignee_id) if task.assignee_id is not None else None
    deadline = task.deadline
    if deadline is not None and deadline.tzinfo is None:
        deadline = deadline.replace(tzinfo=timezone.utc)
    return {
        "id": task.id,
        "project_id": task.project_id,
        "title": task.title,
        "description": task.description,
        "status": task.status,
        "deadline": deadline,
        "assignee_id": assignee.public_id if assignee else None,
        "assignee_name": assignee.name if assignee else None,
        "created_by": creator.public_id,
        "created_by_name": creator.name,
        "assigned_to_me": task.assignee_id == current_user_id,
        "issued_by_me": task.created_by_id == current_user_id,
        "is_overdue": deadline is not None and deadline < datetime.now(timezone.utc) and task.status != "done",
        "created_at": task.created_at,
        "updated_at": task.updated_at,
    }


def _require_task_participant(db: Session, task: Task, user: User):
    _, member = require_project_access(db, task.project_id, user.id)
    if user.id not in (task.created_by_id, task.assignee_id):
        raise HTTPException(status_code=403, detail="Only the task issuer and assignee can access it")
    return member


def _assignee(db: Session, project_id: int, public_id: str | None) -> int | None:
    if public_id is None:
        return None
    target = db.query(User).filter_by(public_id=public_id.upper()).first()
    if target is None or db.query(ProjectMember).filter_by(project_id=project_id, user_id=target.id).first() is None:
        raise HTTPException(status_code=422, detail="Assignee must be a member of this project")
    return target.id


@router.get("/projects/{project_id}/tasks")
def list_tasks(project_id: int, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    require_project_access(db, project_id, user.id)
    tasks = db.query(Task).filter(
        Task.project_id == project_id,
        or_(Task.created_by_id == user.id, Task.assignee_id == user.id),
    ).order_by(Task.created_at.desc()).all()
    return [_task_out(db, task, user.id) for task in tasks]


@router.post("/projects/{project_id}/tasks", status_code=status.HTTP_201_CREATED)
def create_task(
    project_id: int,
    payload: TaskCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    _, member = require_project_access(db, project_id, user.id)
    require_task_permission(db, member, "task.create")
    task = Task(
        project_id=project_id,
        title=payload.title.strip(),
        description=payload.description.strip(),
        status=payload.status,
        deadline=payload.deadline,
        assignee_id=_assignee(db, project_id, payload.assignee_id),
        created_by_id=user.id,
    )
    db.add(task)
    db.flush()
    if task.assignee_id is not None and task.assignee_id != user.id:
        add_notification(
            db,
            task.assignee_id,
            "task_assigned",
            "Вам назначили задачу",
            f"В проекте вам назначена задача «{task.title}».",
            {"task_id": task.id, "project_id": project_id},
        )
    db.commit()
    db.refresh(task)
    return _task_out(db, task, user.id)


@router.patch("/tasks/{task_id}")
def update_task(
    task_id: int,
    payload: TaskUpdate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    task = db.get(Task, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="Task not found")
    member = _require_task_participant(db, task, user)
    require_task_permission(db, member, "task.edit")
    changes = payload.model_dump(exclude_unset=True)
    old_assignee_id = task.assignee_id
    if "assignee_id" in changes:
        task.assignee_id = _assignee(db, task.project_id, changes.pop("assignee_id"))
    for field, value in changes.items():
        if value is not None or field == "deadline":
            setattr(task, field, value.strip() if isinstance(value, str) else value)
    if task.assignee_id is not None and task.assignee_id != old_assignee_id and task.assignee_id != user.id:
        add_notification(
            db,
            task.assignee_id,
            "task_assigned",
            "Вам назначили задачу",
            f"В проекте вам назначена задача «{task.title}».",
            {"task_id": task.id, "project_id": task.project_id},
        )
    db.commit()
    db.refresh(task)
    return _task_out(db, task, user.id)


@router.delete("/tasks/{task_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_task(task_id: int, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    task = db.get(Task, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="Task not found")
    member = _require_task_participant(db, task, user)
    require_task_permission(db, member, "task.delete")
    db.delete(task)
    db.commit()


@router.post("/tasks/{task_id}/publish")
def publish_task_for_review(
    task_id: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    task = db.get(Task, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="Task not found")
    _require_task_participant(db, task, user)
    if task.assignee_id != user.id:
        raise HTTPException(status_code=403, detail="Only the assignee can publish this task")
    if task.status == "done":
        raise HTTPException(status_code=409, detail="Task is already closed")
    if task.status == "review":
        raise HTTPException(status_code=409, detail="Task is already waiting for review")
    task.status = "review"
    issuer = db.get(User, task.created_by_id)
    if issuer.id != user.id:
        add_notification(
            db,
            issuer.id,
            "task_review_requested",
            "Задача ожидает проверки",
            f"{user.name} отправил задачу «{task.title}» на проверку.",
            {"task_id": task.id, "project_id": task.project_id},
        )
    db.commit()
    db.refresh(task)
    return _task_out(db, task, user.id)


@router.post("/tasks/{task_id}/review")
def review_task(
    task_id: int,
    payload: TaskReview,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    task = db.get(Task, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="Task not found")
    _require_task_participant(db, task, user)
    if task.created_by_id != user.id:
        raise HTTPException(status_code=403, detail="Only the task issuer can review it")
    if task.status != "review":
        raise HTTPException(status_code=409, detail="Task is not waiting for review")
    assignee_id = task.assignee_id
    if payload.decision == "approve":
        task.status = "done"
        notification_type = "task_review_approved"
        title = "Задача принята"
        body = f"Задача «{task.title}» проверена и закрыта."
    else:
        task.status = "in_progress"
        notification_type = "task_review_returned"
        title = "Задачу вернули в работу"
        body = f"Задача «{task.title}» требует доработки."
    if assignee_id is not None and assignee_id != user.id:
        add_notification(
            db,
            assignee_id,
            notification_type,
            title,
            body,
            {"task_id": task.id, "project_id": task.project_id},
        )
    db.commit()
    db.refresh(task)
    return _task_out(db, task, user.id)


@router.get("/tasks/{task_id}/messages")
def list_task_messages(
    task_id: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    task = db.get(Task, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="Task not found")
    _require_task_participant(db, task, user)
    messages = db.query(TaskMessage).filter_by(task_id=task_id).order_by(TaskMessage.created_at).all()
    return [
        {
            "id": message.id,
            "task_id": message.task_id,
            "sender_id": db.get(User, message.sender_id).public_id,
            "sender_name": db.get(User, message.sender_id).name,
            "body": message.body,
            "created_at": message.created_at,
        }
        for message in messages
    ]


@router.post("/tasks/{task_id}/messages", status_code=status.HTTP_201_CREATED)
def create_task_message(
    task_id: int,
    payload: TaskMessageCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    task = db.get(Task, task_id)
    if task is None:
        raise HTTPException(status_code=404, detail="Task not found")
    _require_task_participant(db, task, user)
    message = TaskMessage(task_id=task_id, sender_id=user.id, body=payload.body.strip())
    db.add(message)
    db.flush()
    recipient_id = task.created_by_id if user.id == task.assignee_id else task.assignee_id
    if recipient_id is not None and recipient_id != user.id:
        add_notification(
            db,
            recipient_id,
            "task_message",
            "Новое сообщение по задаче",
            f"{user.name}: {message.body[:140]}",
            {"task_id": task.id, "message_id": message.id},
        )
    db.commit()
    db.refresh(message)
    return {
        "id": message.id,
        "task_id": message.task_id,
        "sender_id": user.public_id,
        "sender_name": user.name,
        "body": message.body,
        "created_at": message.created_at,
    }
