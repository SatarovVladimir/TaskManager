"""Persistent entities for users, groups, projects, and tasks."""

from datetime import datetime, timezone

from sqlalchemy import JSON, Boolean, DateTime, ForeignKey, Integer, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base


def utc_now() -> datetime:
	return datetime.now(timezone.utc)


class User(Base):
	__tablename__ = "users"

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	public_id: Mapped[str] = mapped_column(String(20), unique=True, index=True)
	name: Mapped[str] = mapped_column(String(120))
	email: Mapped[str] = mapped_column(String(254), unique=True, index=True)
	password_hash: Mapped[str] = mapped_column(String(255))
	work_emails: Mapped[list[str]] = mapped_column(JSON, default=list)
	phone: Mapped[str | None] = mapped_column(String(50), nullable=True)
	position: Mapped[str | None] = mapped_column(String(120), nullable=True)
	department: Mapped[str | None] = mapped_column(String(120), nullable=True)
	created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)


class WorkGroup(Base):
	__tablename__ = "work_groups"

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	name: Mapped[str] = mapped_column(String(120))
	created_by_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
	created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)


class Role(Base):
	__tablename__ = "roles"
	__table_args__ = (UniqueConstraint("group_id", "name", name="uq_role_group_name"),)

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	group_id: Mapped[int] = mapped_column(ForeignKey("work_groups.id", ondelete="CASCADE"), index=True)
	name: Mapped[str] = mapped_column(String(80))
	permissions: Mapped[list[str]] = mapped_column(JSON, default=list)


class GroupMember(Base):
	__tablename__ = "group_members"
	__table_args__ = (UniqueConstraint("group_id", "user_id", name="uq_group_member"),)

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	group_id: Mapped[int] = mapped_column(ForeignKey("work_groups.id", ondelete="CASCADE"), index=True)
	user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
	role_id: Mapped[int | None] = mapped_column(ForeignKey("roles.id", ondelete="SET NULL"), nullable=True)
	is_admin: Mapped[bool] = mapped_column(Boolean, default=False)
	joined_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)


class Invitation(Base):
	__tablename__ = "invitations"

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	group_id: Mapped[int] = mapped_column(ForeignKey("work_groups.id", ondelete="CASCADE"), index=True)
	sender_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
	recipient_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
	status: Mapped[str] = mapped_column(String(20), default="pending")
	created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)


class Project(Base):
	__tablename__ = "projects"
	__table_args__ = (UniqueConstraint("group_id", "name", name="uq_project_group_name"),)

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	group_id: Mapped[int] = mapped_column(ForeignKey("work_groups.id", ondelete="CASCADE"), index=True)
	name: Mapped[str] = mapped_column(String(120))
	description: Mapped[str] = mapped_column(String(1000), default="")
	created_by_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
	created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)


class ProjectMember(Base):
	__tablename__ = "project_members"
	__table_args__ = (UniqueConstraint("project_id", "user_id", name="uq_project_member"),)

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	project_id: Mapped[int] = mapped_column(ForeignKey("projects.id", ondelete="CASCADE"), index=True)
	user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
	added_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)


class Task(Base):
	__tablename__ = "tasks"

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	project_id: Mapped[int] = mapped_column(ForeignKey("projects.id", ondelete="CASCADE"), index=True)
	title: Mapped[str] = mapped_column(String(160))
	description: Mapped[str] = mapped_column(String(2000), default="")
	status: Mapped[str] = mapped_column(String(24), default="todo")
	deadline: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
	assignee_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="SET NULL"), nullable=True)
	created_by_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
	created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)
	updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now, onupdate=utc_now)


class TaskMessage(Base):
	__tablename__ = "task_messages"

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	task_id: Mapped[int] = mapped_column(ForeignKey("tasks.id", ondelete="CASCADE"), index=True)
	sender_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
	body: Mapped[str] = mapped_column(Text)
	created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)


class Notification(Base):
	__tablename__ = "notifications"

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
	type: Mapped[str] = mapped_column(String(40))
	title: Mapped[str] = mapped_column(String(160))
	body: Mapped[str] = mapped_column(String(500))
	payload: Mapped[dict] = mapped_column(JSON, default=dict)
	is_read: Mapped[bool] = mapped_column(Boolean, default=False)
	created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)


class GroupMessage(Base):
	__tablename__ = "group_messages"

	id: Mapped[int] = mapped_column(Integer, primary_key=True)
	group_id: Mapped[int] = mapped_column(ForeignKey("work_groups.id", ondelete="CASCADE"), index=True)
	sender_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
	body: Mapped[str] = mapped_column(Text)
	created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utc_now)
