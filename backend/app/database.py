"""SQLite database configuration for local development."""

import os

from sqlalchemy import create_engine, event, inspect, text
from sqlalchemy.orm import DeclarativeBase, sessionmaker


DATABASE_URL = os.getenv("DATABASE_URL", "sqlite:///./office_task_tracker.db")
connect_args = {"check_same_thread": False} if DATABASE_URL.startswith("sqlite") else {}
engine = create_engine(DATABASE_URL, connect_args=connect_args)
SessionLocal = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)


class Base(DeclarativeBase):
	pass


if DATABASE_URL.startswith("sqlite"):
	@event.listens_for(engine, "connect")
	def enable_sqlite_foreign_keys(connection, _record):
		cursor = connection.cursor()
		cursor.execute("PRAGMA foreign_keys=ON")
		cursor.close()


def get_db():
	db = SessionLocal()
	try:
		yield db
	finally:
		db.close()


def init_db() -> None:
	from app import models  # noqa: F401

	Base.metadata.create_all(bind=engine)

	task_columns = {column["name"] for column in inspect(engine).get_columns("tasks")}
	if "deadline" not in task_columns:
		with engine.begin() as connection:
			connection.execute(text("ALTER TABLE tasks ADD COLUMN deadline DATETIME"))

	user_columns = {column["name"] for column in inspect(engine).get_columns("users")}
	user_migrations = {
		"work_emails": "ALTER TABLE users ADD COLUMN work_emails JSON NOT NULL DEFAULT '[]'",
		"phone": "ALTER TABLE users ADD COLUMN phone VARCHAR(50)",
		"position": "ALTER TABLE users ADD COLUMN position VARCHAR(120)",
		"department": "ALTER TABLE users ADD COLUMN department VARCHAR(120)",
	}
	with engine.begin() as connection:
		for column_name, statement in user_migrations.items():
			if column_name not in user_columns:
				connection.execute(text(statement))
