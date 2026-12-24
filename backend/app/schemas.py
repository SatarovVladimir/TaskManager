"""Validated API request and response schemas."""

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict, EmailStr, Field


PermissionKey = Literal["task.create", "task.edit", "task.delete", "group.invite"]
TaskStatus = Literal["todo", "in_progress"]
ReviewDecision = Literal["approve", "return"]


class UserCreate(BaseModel):
	name: str = Field(min_length=2, max_length=120)
	email: EmailStr
	password: str = Field(min_length=8, max_length=128)
	initial_group_name: str | None = Field(default=None, max_length=120)


class UserLogin(BaseModel):
	email: EmailStr
	password: str


class UserProfileUpdate(BaseModel):
	name: str = Field(min_length=2, max_length=120)
	email: EmailStr
	work_emails: list[EmailStr] = Field(default_factory=list, max_length=10)
	phone: str | None = Field(
		default=None,
		pattern=r"^\+7 \(\d{3}\)-\d{3}-\d{2}-\d{2}$",
	)
	position: str | None = Field(default=None, max_length=120)
	department: str | None = Field(default=None, max_length=120)


class PasswordChange(BaseModel):
	old_password: str = Field(min_length=1, max_length=128)
	new_password: str = Field(min_length=8, max_length=128)


class UserOut(BaseModel):
	id: int
	public_id: str
	name: str
	email: EmailStr
	work_emails: list[EmailStr] = Field(default_factory=list)
	phone: str | None = None
	position: str | None = None
	department: str | None = None

	model_config = ConfigDict(from_attributes=True)


class AuthOut(BaseModel):
	access_token: str
	token_type: str = "bearer"
	user: UserOut


class GroupCreate(BaseModel):
	name: str = Field(min_length=2, max_length=120)


class InviteCreate(BaseModel):
	user_id: str = Field(pattern=r"^USR-[A-F0-9]{8}$")


class RoleCreate(BaseModel):
	name: str = Field(min_length=2, max_length=80)
	permissions: list[PermissionKey] = Field(max_length=4)


class RoleUpdate(BaseModel):
	name: str | None = Field(default=None, min_length=2, max_length=80)
	permissions: list[PermissionKey] | None = Field(default=None, max_length=4)


class RoleAssign(BaseModel):
	role_id: int | None


class ProjectCreate(BaseModel):
	name: str = Field(min_length=2, max_length=120)
	description: str = Field(default="", max_length=1000)


class ProjectMemberCreate(BaseModel):
	user_id: str = Field(min_length=5, max_length=20)


class TaskCreate(BaseModel):
	title: str = Field(min_length=2, max_length=160)
	description: str = Field(default="", max_length=2000)
	status: TaskStatus = "todo"
	deadline: datetime | None = None
	assignee_id: str | None = None


class TaskUpdate(BaseModel):
	title: str | None = Field(default=None, min_length=2, max_length=160)
	description: str | None = Field(default=None, max_length=2000)
	deadline: datetime | None = None
	assignee_id: str | None = None


class TaskReview(BaseModel):
	decision: ReviewDecision


class TaskMessageCreate(BaseModel):
	body: str = Field(min_length=1, max_length=2000)


class GroupMessageCreate(BaseModel):
	body: str = Field(min_length=1, max_length=3000)
	mentioned_user_ids: list[str] = Field(default_factory=list, max_length=100)
