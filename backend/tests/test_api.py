import os
import tempfile
import unittest

database_file = tempfile.NamedTemporaryFile(suffix=".db", delete=False)
database_file.close()
os.environ["DATABASE_URL"] = f"sqlite:///{database_file.name}"
os.environ["SECRET_KEY"] = "test-secret-key-long-enough-for-hs256"

from fastapi.testclient import TestClient

from app.database import Base, SessionLocal, engine
from app.main import app
from app.models import Notification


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
        role_feed = self.client.get("/notifications", headers=worker_headers).json()
        self.assertIn(
            "role_changed",
            {item["type"] for item in role_feed["items"]},
        )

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
        project_feed = self.client.get("/notifications", headers=worker_headers).json()
        self.assertIn(
            "project_added",
            {item["type"] for item in project_feed["items"]},
        )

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

    def test_task_visibility_chat_review_and_notifications(self):
        admin, admin_headers = self._register("issuer@example.com", "Issuer", "Delivery")
        assignee, assignee_headers = self._register("assignee@example.com", "Assignee")
        observer, observer_headers = self._register("observer@example.com", "Observer")
        group_id = self.client.get("/groups", headers=admin_headers).json()[0]["id"]

        for person, headers in ((assignee, assignee_headers), (observer, observer_headers)):
            invitation = self.client.post(
                f"/groups/{group_id}/invitations",
                headers=admin_headers,
                json={"user_id": person["user"]["public_id"]},
            ).json()
            accepted = self.client.post(
                f"/invitations/{invitation['id']}/accept", headers=headers
            )
            self.assertEqual(accepted.status_code, 200, accepted.text)

        project = self.client.post(
            f"/groups/{group_id}/projects",
            headers=admin_headers,
            json={"name": "Release", "description": "Delivery tasks"},
        ).json()
        project_id = project["id"]
        for person in (assignee, observer):
            added = self.client.post(
                f"/projects/{project_id}/members",
                headers=admin_headers,
                json={"user_id": person["user"]["public_id"]},
            )
            self.assertEqual(added.status_code, 201, added.text)
        observer_feed = self.client.get("/notifications", headers=observer_headers).json()
        self.assertIn(
            "project_added",
            {item["type"] for item in observer_feed["items"]},
        )

        due_date = "2027-01-15T17:00:00+00:00"
        own_task = self.client.post(
            f"/projects/{project_id}/tasks",
            headers=admin_headers,
            json={
                "title": "Prepare report",
                "description": "First task",
                "assignee_id": assignee["user"]["public_id"],
                "deadline": due_date,
            },
        )
        self.assertEqual(own_task.status_code, 201, own_task.text)
        task_id = own_task.json()["id"]
        assignee_feed = self.client.get("/notifications", headers=assignee_headers).json()
        self.assertIn(
            "task_assigned",
            {item["type"] for item in assignee_feed["items"]},
        )
        other_task = self.client.post(
            f"/projects/{project_id}/tasks",
            headers=admin_headers,
            json={
                "title": "Review contract",
                "assignee_id": observer["user"]["public_id"],
            },
        )
        self.assertEqual(other_task.status_code, 201, other_task.text)

        assignee_tasks = self.client.get(
            f"/projects/{project_id}/tasks", headers=assignee_headers
        ).json()
        self.assertEqual([task["id"] for task in assignee_tasks], [task_id])
        self.assertTrue(assignee_tasks[0]["assigned_to_me"])
        self.assertEqual(assignee_tasks[0]["deadline"], due_date)

        forbidden_chat = self.client.get(
            f"/tasks/{task_id}/messages", headers=observer_headers
        )
        self.assertEqual(forbidden_chat.status_code, 403)
        message = self.client.post(
            f"/tasks/{task_id}/messages",
            headers=assignee_headers,
            json={"body": "Готово к проверке"},
        )
        self.assertEqual(message.status_code, 201, message.text)
        self.assertEqual(message.json()["sender_id"], assignee["user"]["public_id"])

        published = self.client.post(
            f"/tasks/{task_id}/publish", headers=assignee_headers
        )
        self.assertEqual(published.status_code, 200, published.text)
        self.assertEqual(published.json()["status"], "review")
        issuer_feed = self.client.get("/notifications", headers=admin_headers).json()
        self.assertEqual(
            {item["type"] for item in issuer_feed["items"]},
            {"task_review_requested", "task_message"},
        )

        returned = self.client.post(
            f"/tasks/{task_id}/review",
            headers=admin_headers,
            json={"decision": "return"},
        )
        self.assertEqual(returned.status_code, 200, returned.text)
        self.assertEqual(returned.json()["status"], "in_progress")

        republished = self.client.post(
            f"/tasks/{task_id}/publish", headers=assignee_headers
        )
        self.assertEqual(republished.status_code, 200, republished.text)
        closed = self.client.post(
            f"/tasks/{task_id}/review",
            headers=admin_headers,
            json={"decision": "approve"},
        )
        self.assertEqual(closed.status_code, 200, closed.text)
        self.assertEqual(closed.json()["status"], "done")

        assignee_feed = self.client.get("/notifications", headers=assignee_headers).json()
        self.assertIn(
            "task_review_returned",
            {item["type"] for item in assignee_feed["items"]},
        )
        self.assertIn(
            "task_review_approved",
            {item["type"] for item in assignee_feed["items"]},
        )
        self.assertTrue(assignee_feed["unread_count"] >= 3)
        unread_item = next(item for item in assignee_feed["items"] if not item["is_read"])
        marked = self.client.post(
            f"/notifications/{unread_item['id']}/read", headers=assignee_headers
        )
        self.assertEqual(marked.status_code, 204)
        refreshed_feed = self.client.get("/notifications", headers=assignee_headers).json()
        self.assertEqual(refreshed_feed["unread_count"], assignee_feed["unread_count"] - 1)

    def test_profile_update_and_password_requires_old_password(self):
        _, headers = self._register("profile@example.com", "Old name")
        changed_profile = self.client.patch(
            "/auth/me",
            headers=headers,
            json={"name": "New name", "email": "new-profile@example.com"},
        )
        self.assertEqual(changed_profile.status_code, 200, changed_profile.text)
        self.assertEqual(changed_profile.json()["name"], "New name")
        self.assertEqual(changed_profile.json()["email"], "new-profile@example.com")

        rejected = self.client.post(
            "/auth/me/password",
            headers=headers,
            json={"old_password": "wrong-password", "new_password": "new-strong-pass"},
        )
        self.assertEqual(rejected.status_code, 400)
        changed = self.client.post(
            "/auth/me/password",
            headers=headers,
            json={"old_password": "strong-pass-123", "new_password": "new-strong-pass"},
        )
        self.assertEqual(changed.status_code, 204)
        old_login = self.client.post(
            "/auth/login",
            json={"email": "new-profile@example.com", "password": "strong-pass-123"},
        )
        self.assertEqual(old_login.status_code, 401)
        new_login = self.client.post(
            "/auth/login",
            json={"email": "new-profile@example.com", "password": "new-strong-pass"},
        )
        self.assertEqual(new_login.status_code, 200)

    def test_only_read_notifications_can_be_deleted_by_owner(self):
        account, headers = self._register("notify@example.com", "Reader")
        db = SessionLocal()
        unread = Notification(
            user_id=account["user"]["id"],
            type="task_assigned",
            title="New task",
            body="A task was assigned",
        )
        read = Notification(
            user_id=account["user"]["id"],
            type="role_changed",
            title="Role updated",
            body="Your role changed",
            is_read=True,
        )
        db.add_all([unread, read])
        db.commit()
        unread_id, read_id = unread.id, read.id
        db.close()

        denied = self.client.delete(f"/notifications/{unread_id}", headers=headers)
        self.assertEqual(denied.status_code, 409)
        deleted = self.client.delete(f"/notifications/{read_id}", headers=headers)
        self.assertEqual(deleted.status_code, 204)
        remaining = self.client.get("/notifications", headers=headers).json()
        self.assertEqual([item["id"] for item in remaining["items"]], [unread_id])

    def test_profile_invite_permission_and_group_mentions(self):
        admin, admin_headers = self._register("owner.profile@example.com", "Owner", "People")
        worker, worker_headers = self._register("worker.profile@example.com", "Worker")
        mentioned, mentioned_headers = self._register("mentioned.profile@example.com", "Mentioned")
        invitee, _invitee_headers = self._register("invitee.profile@example.com", "Invitee")
        group_id = self.client.get("/groups", headers=admin_headers).json()[0]["id"]

        profile = self.client.patch(
            "/auth/me",
            headers=worker_headers,
            json={
                "name": "Alex Worker",
                "email": "alex.profile@example.com",
                "work_emails": ["alex@company.example", "alex.team@company.example"],
                "phone": "+7 (999)-123-45-67",
                "position": "Designer",
                "department": "Product",
            },
        )
        self.assertEqual(profile.status_code, 200, profile.text)
        public_profile = self.client.get(
            f"/auth/users/{worker['user']['public_id']}", headers=admin_headers
        )
        self.assertEqual(public_profile.status_code, 200, public_profile.text)
        self.assertEqual(public_profile.json()["phone"], "+7 (999)-123-45-67")
        self.assertEqual(public_profile.json()["department"], "Product")

        invalid_phone = self.client.patch(
            "/auth/me",
            headers=worker_headers,
            json={
                "name": "Alex Worker",
                "email": "alex.profile@example.com",
                "phone": "9890845903809354",
            },
        )
        self.assertEqual(invalid_phone.status_code, 422)

        role = self.client.post(
            f"/groups/{group_id}/roles",
            headers=admin_headers,
            json={"name": "Recruiter", "permissions": ["group.invite"]},
        )
        self.assertEqual(role.status_code, 201, role.text)

        for person, headers in ((worker, worker_headers), (mentioned, mentioned_headers)):
            invitation = self.client.post(
                f"/groups/{group_id}/invitations",
                headers=admin_headers,
                json={"user_id": person["user"]["public_id"]},
            ).json()
            accepted = self.client.post(
                f"/invitations/{invitation['id']}/accept", headers=headers
            )
            self.assertEqual(accepted.status_code, 200, accepted.text)

        worker_groups = self.client.get("/groups", headers=worker_headers).json()
        self.assertFalse(worker_groups[0]["can_invite"])
        denied_invite = self.client.post(
            f"/groups/{group_id}/invitations",
            headers=worker_headers,
            json={"user_id": admin["user"]["public_id"]},
        )
        self.assertEqual(denied_invite.status_code, 403)

        assigned = self.client.put(
            f"/groups/{group_id}/members/{worker['user']['public_id']}/role",
            headers=admin_headers,
            json={"role_id": role.json()["id"]},
        )
        self.assertEqual(assigned.status_code, 200, assigned.text)
        worker_groups = self.client.get("/groups", headers=worker_headers).json()
        self.assertTrue(worker_groups[0]["can_invite"])
        allowed_invite = self.client.post(
            f"/groups/{group_id}/invitations",
            headers=worker_headers,
            json={"user_id": invitee["user"]["public_id"]},
        )
        self.assertEqual(allowed_invite.status_code, 201, allowed_invite.text)

        invited = self.client.post(
            f"/groups/{group_id}/invitations",
            headers=worker_headers,
            json={"user_id": "USR-NO-SUCH"},
        )
        self.assertEqual(invited.status_code, 422)

        message = self.client.post(
            f"/groups/{group_id}/chat/messages",
            headers=worker_headers,
            json={
                "body": "@Mentioned, please check this",
                "mentioned_user_ids": [mentioned["user"]["public_id"]],
            },
        )
        self.assertEqual(message.status_code, 201, message.text)
        history = self.client.get(
            f"/groups/{group_id}/chat/messages", headers=mentioned_headers
        )
        self.assertEqual(history.status_code, 200, history.text)
        self.assertEqual(len(history.json()), 1)

        feed = self.client.get("/notifications", headers=mentioned_headers).json()
        self.assertIn("group_mention", {item["type"] for item in feed["items"]})


if __name__ == "__main__":
    unittest.main()