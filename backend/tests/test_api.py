import os
import tempfile
import unittest

database_file = tempfile.NamedTemporaryFile(suffix=".db", delete=False)
database_file.close()
os.environ["DATABASE_URL"] = f"sqlite:///{database_file.name}"
os.environ["SECRET_KEY"] = "test-secret-key-long-enough-for-hs256"

from fastapi.testclient import TestClient

from app.database import Base, engine
from app.main import app


class WorkspaceApiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.client_context = TestClient(app)
        cls.client = cls.client_context.__enter__()

    @classmethod
    def tearDownClass(cls):
        cls.client_context.__exit__(None, None, None)
        engine.dispose()
        os.unlink(database_file.name)

    def setUp(self):
        Base.metadata.drop_all(bind=engine)
        Base.metadata.create_all(bind=engine)

    def _register(self, email, name, group_name=None):
        response = self.client.post("/auth/register", json={
            "name": name,
            "email": email,
            "password": "strong-pass-123",
            "initial_group_name": group_name,
        })
        self.assertEqual(response.status_code, 201, response.text)
        data = response.json()
        return data, {"Authorization": f"Bearer {data['access_token']}"}

    def test_group_roles_projects_and_task_permissions(self):
        admin, admin_headers = self._register("admin@example.com", "Admin", "Design team")
        worker, worker_headers = self._register("worker@example.com", "Worker")
        group = self.client.get("/groups", headers=admin_headers).json()[0]
        group_id = group["id"]

        invite = self.client.post(
            f"/groups/{group_id}/invitations",
            headers=admin_headers,
            json={"user_id": worker["user"]["public_id"]},
        )
        self.assertEqual(invite.status_code, 201, invite.text)
        inbox = self.client.get("/invitations", headers=worker_headers).json()
        self.assertEqual(len(inbox), 1)
        accepted = self.client.post(
            f"/invitations/{inbox[0]['id']}/accept", headers=worker_headers
        )
        self.assertEqual(accepted.status_code, 200, accepted.text)

        role = self.client.post(
            f"/groups/{group_id}/roles",
            headers=admin_headers,
            json={"name": "Task creator", "permissions": ["task.create"]},
        )
        self.assertEqual(role.status_code, 201, role.text)
        assigned = self.client.put(
            f"/groups/{group_id}/members/{worker['user']['public_id']}/role",
            headers=admin_headers,
            json={"role_id": role.json()["id"]},
        )
        self.assertEqual(assigned.status_code, 200, assigned.text)

        project = self.client.post(
            f"/groups/{group_id}/projects",
            headers=admin_headers,
            json={"name": "Website", "description": "First project"},
        )
        self.assertEqual(project.status_code, 201, project.text)
        project_id = project.json()["id"]
        added = self.client.post(
            f"/projects/{project_id}/members",
            headers=admin_headers,
            json={"user_id": worker["user"]["public_id"]},
        )
        self.assertEqual(added.status_code, 201, added.text)

        created = self.client.post(
            f"/projects/{project_id}/tasks",
            headers=worker_headers,
            json={"title": "Prepare layout", "assignee_id": worker["user"]["public_id"]},
        )
        self.assertEqual(created.status_code, 201, created.text)
        task_id = created.json()["id"]
        denied_edit = self.client.patch(
            f"/tasks/{task_id}", headers=worker_headers, json={"title": "Changed"}
        )
        self.assertEqual(denied_edit.status_code, 403)
        denied_delete = self.client.delete(f"/tasks/{task_id}", headers=worker_headers)
        self.assertEqual(denied_delete.status_code, 403)

        updated_role = self.client.patch(
            f"/groups/{group_id}/roles/{role.json()['id']}",
            headers=admin_headers,
            json={"permissions": ["task.create", "task.edit", "task.delete"]},
        )
        self.assertEqual(updated_role.status_code, 200, updated_role.text)
        edited = self.client.patch(
            f"/tasks/{task_id}", headers=worker_headers, json={"title": "Changed"}
        )
        self.assertEqual(edited.status_code, 200, edited.text)
        removed = self.client.delete(f"/tasks/{task_id}", headers=worker_headers)
        self.assertEqual(removed.status_code, 204)

        removed_member = self.client.delete(
            f"/groups/{group_id}/members/{worker['user']['public_id']}",
            headers=admin_headers,
        )
        self.assertEqual(removed_member.status_code, 204)
        revoked_access = self.client.get(
            f"/groups/{group_id}/members", headers=worker_headers
        )
        self.assertEqual(revoked_access.status_code, 403)

    def test_non_admin_cannot_manage_members_or_projects(self):
        admin, admin_headers = self._register("owner@example.com", "Owner", "Operations")
        worker, worker_headers = self._register("member@example.com", "Member")
        group_id = self.client.get("/groups", headers=admin_headers).json()[0]["id"]
        invite = self.client.post(
            f"/groups/{group_id}/invitations",
            headers=admin_headers,
            json={"user_id": worker["user"]["public_id"]},
        ).json()
        self.client.post(f"/invitations/{invite['id']}/accept", headers=worker_headers)

        denied_project = self.client.post(
            f"/groups/{group_id}/projects",
            headers=worker_headers,
            json={"name": "Private project"},
        )
        self.assertEqual(denied_project.status_code, 403)
        denied_role = self.client.post(
            f"/groups/{group_id}/roles",
            headers=worker_headers,
            json={"name": "Unauthorized", "permissions": ["task.delete"]},
        )
        self.assertEqual(denied_role.status_code, 403)
        denied_remove = self.client.delete(
            f"/groups/{group_id}/members/{admin['user']['public_id']}",
            headers=worker_headers,
        )
        self.assertEqual(denied_remove.status_code, 403)


if __name__ == "__main__":
    unittest.main()