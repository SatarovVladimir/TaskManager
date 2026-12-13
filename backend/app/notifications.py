"""Helpers for creating durable in-app notifications."""

from sqlalchemy.orm import Session

from app.models import Notification


def add_notification(
	db: Session,
	user_id: int,
	type: str,
	title: str,
	body: str,
	payload: dict | None = None,
) -> None:
	db.add(Notification(
		user_id=user_id,
		type=type,
		title=title,
		body=body,
		payload=payload or {},
	))