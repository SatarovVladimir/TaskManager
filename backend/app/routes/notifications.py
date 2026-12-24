"""In-app notification feed endpoints."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import get_current_user
from app.models import Notification, User


router = APIRouter()


def _notification_out(item: Notification) -> dict:
	return {
		"id": item.id,
		"type": item.type,
		"title": item.title,
		"body": item.body,
		"payload": item.payload,
		"is_read": item.is_read,
		"created_at": item.created_at,
	}


@router.get("/notifications")
def list_notifications(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
	items = db.query(Notification).filter_by(user_id=user.id).order_by(Notification.created_at.desc()).limit(100).all()
	return {"items": [_notification_out(item) for item in items], "unread_count": sum(not item.is_read for item in items)}


@router.post("/notifications/{notification_id}/read", status_code=status.HTTP_204_NO_CONTENT)
def mark_notification_read(
	notification_id: int,
	db: Session = Depends(get_db),
	user: User = Depends(get_current_user),
):
	item = db.query(Notification).filter_by(id=notification_id, user_id=user.id).first()
	if item is None:
		raise HTTPException(status_code=404, detail="Notification not found")
	item.is_read = True
	db.commit()


@router.delete("/notifications/{notification_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_notification(
	notification_id: int,
	db: Session = Depends(get_db),
	user: User = Depends(get_current_user),
):
	item = db.query(Notification).filter_by(id=notification_id, user_id=user.id).first()
	if item is None:
		raise HTTPException(status_code=404, detail="Notification not found")
	if not item.is_read:
		raise HTTPException(status_code=409, detail="Read the notification before deleting it")
	db.delete(item)
	db.commit()


@router.post("/notifications/read-all", status_code=status.HTTP_204_NO_CONTENT)
def mark_all_notifications_read(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
	db.query(Notification).filter_by(user_id=user.id, is_read=False).update({Notification.is_read: True})
	db.commit()