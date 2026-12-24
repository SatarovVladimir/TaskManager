import os
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.database import init_db
from app.routes.auth import router as auth_router
from app.routes.groups import router as groups_router
from app.routes.notifications import router as notifications_router
from app.routes.projects import router as projects_router
from app.routes.tasks import router as tasks_router


@asynccontextmanager
async def lifespan(_app: FastAPI):
    init_db()
    yield


app = FastAPI(title="Office Task Tracker API", lifespan=lifespan)
origins = os.getenv(
    "CORS_ORIGINS",
    "http://localhost:8080,http://127.0.0.1:8080,http://localhost:8081,http://127.0.0.1:8081,http://localhost:8082,http://127.0.0.1:8082",
)
app.add_middleware(
    CORSMiddleware,
    allow_origins=[origin.strip() for origin in origins.split(",") if origin.strip()],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)
app.include_router(auth_router, prefix="/auth", tags=["auth"])
app.include_router(groups_router, prefix="", tags=["groups", "invitations", "roles"])
app.include_router(notifications_router, prefix="", tags=["notifications"])
app.include_router(projects_router, prefix="", tags=["projects"])
app.include_router(tasks_router, prefix="", tags=["tasks"])


@app.get("/")
def read_root():
    return {"message": "Office Task Tracker API"}
