"""Group membership, invitation, and custom-role endpoints."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session

from app.database import get_db
from app.dependencies import get_current_user, require_group_admin, require_group_member
from app.models import GroupMember, Invitation, Project, ProjectMember, Role, User, WorkGroup, GroupMessage
from app.notifications import add_notification
from app.schemas import GroupCreate, GroupMessageCreate, InviteCreate, RoleAssign, RoleCreate, RoleUpdate


router = APIRouter()


def _role_out(role: Role) -> dict:
    return {"id": role.id, "name": role.name, "permissions": role.permissions}


def _member_out(db: Session, member: GroupMember) -> dict:
    user = db.get(User, member.user_id)
    role = db.get(Role, member.role_id) if member.role_id is not None else None
    return {
        "user_id": user.public_id,
        "name": user.name,
        "email": user.email,
        "is_admin": member.is_admin,
        "role": _role_out(role) if role else None,
    }


def _invite_out(db: Session, invite: Invitation) -> dict:
    group = db.get(WorkGroup, invite.group_id)
    sender = db.get(User, invite.sender_id)
    recipient = db.get(User, invite.recipient_id)
    return {
        "id": invite.id,
        "group_id": group.id,
        "group_name": group.name,
        "sender_id": sender.public_id,
        "sender_name": sender.name,
        "recipient_id": recipient.public_id,
        "recipient_name": recipient.name,
        "status": invite.status,
    }


@router.post("/groups", status_code=status.HTTP_201_CREATED)
def create_group(
    payload: GroupCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    group = WorkGroup(name=payload.name.strip(), created_by_id=user.id)
    db.add(group)
    db.flush()
    db.add(GroupMember(group_id=group.id, user_id=user.id, is_admin=True))
    db.commit()
    db.refresh(group)
    return {
        "id": group.id,
        "name": group.name,
        "is_admin": True,
        "can_invite": True,
        "member_count": 1,
    }


@router.get("/groups")
def list_groups(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    memberships = db.query(GroupMember).filter_by(user_id=user.id).all()
    result = []
    for membership in memberships:
        group = db.get(WorkGroup, membership.group_id)
        role = db.get(Role, membership.role_id) if membership.role_id is not None else None
        result.append({
            "id": group.id,
            "name": group.name,
            "is_admin": membership.is_admin,
            "can_invite": membership.is_admin or bool(role and "group.invite" in role.permissions),
            "member_count": db.query(GroupMember).filter_by(group_id=group.id).count(),
        })
    return result


@router.get("/groups/{group_id}/members")
def list_members(
    group_id: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    require_group_member(db, group_id, user.id)
    members = db.query(GroupMember).filter_by(group_id=group_id).order_by(GroupMember.joined_at).all()
    return [_member_out(db, member) for member in members]


@router.delete("/groups/{group_id}/members/{user_public_id}", status_code=status.HTTP_204_NO_CONTENT)
def remove_member(
    group_id: int,
    user_public_id: str,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    require_group_admin(db, group_id, user.id)
    target = db.query(User).filter_by(public_id=user_public_id).first()
    if target is None:
        raise HTTPException(status_code=404, detail="User not found")
    membership = db.query(GroupMember).filter_by(group_id=group_id, user_id=target.id).first()
    if membership is None:
        raise HTTPException(status_code=404, detail="Group member not found")
    if membership.is_admin:
        raise HTTPException(status_code=400, detail="The group administrator cannot be removed")
    project_ids = db.query(Project.id).filter_by(group_id=group_id)
    db.query(ProjectMember).filter(
        ProjectMember.user_id == target.id,
        ProjectMember.project_id.in_(project_ids),
    ).delete(synchronize_session=False)
    db.query(Invitation).filter(
        Invitation.group_id == group_id,
        (Invitation.sender_id == target.id) | (Invitation.recipient_id == target.id),
        Invitation.status == "pending",
    ).delete(synchronize_session=False)
    db.delete(membership)
    db.commit()


@router.get("/groups/{group_id}/roles")
def list_roles(
    group_id: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    require_group_member(db, group_id, user.id)
    return [_role_out(role) for role in db.query(Role).filter_by(group_id=group_id).order_by(Role.id).all()]


@router.post("/groups/{group_id}/roles", status_code=status.HTTP_201_CREATED)
def create_role(
    group_id: int,
    payload: RoleCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    require_group_admin(db, group_id, user.id)
    role = Role(group_id=group_id, name=payload.name.strip(), permissions=list(dict.fromkeys(payload.permissions)))
    db.add(role)
    try:
        db.commit()
    except Exception as error:
        db.rollback()
        raise HTTPException(status_code=409, detail="Role name already exists in this group") from error
    db.refresh(role)
    return _role_out(role)


@router.patch("/groups/{group_id}/roles/{role_id}")
def update_role(
    group_id: int,
    role_id: int,
    payload: RoleUpdate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    require_group_admin(db, group_id, user.id)
    role = db.query(Role).filter_by(id=role_id, group_id=group_id).first()
    if role is None:
        raise HTTPException(status_code=404, detail="Role not found")
    changes = payload.model_dump(exclude_unset=True)
    if "name" in changes:
        role.name = changes["name"].strip()
    if "permissions" in changes:
        role.permissions = list(dict.fromkeys(changes["permissions"]))
    group = db.get(WorkGroup, group_id)
    for member in db.query(GroupMember).filter_by(group_id=group_id, role_id=role.id).all():
        if member.user_id != user.id:
            add_notification(
                db,
                member.user_id,
                "role_changed",
                "Изменилась ваша роль",
                f"Администратор обновил роль «{role.name}» в группе «{group.name}».",
                {"group_id": group_id, "role_id": role.id},
            )
    db.commit()
    db.refresh(role)
    return _role_out(role)


@router.delete("/groups/{group_id}/roles/{role_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_role(
    group_id: int,
    role_id: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    require_group_admin(db, group_id, user.id)
    role = db.query(Role).filter_by(id=role_id, group_id=group_id).first()
    if role is None:
        raise HTTPException(status_code=404, detail="Role not found")
    db.query(GroupMember).filter_by(role_id=role.id).update({GroupMember.role_id: None})
    db.delete(role)
    db.commit()


@router.put("/groups/{group_id}/members/{user_public_id}/role")
def assign_role(
    group_id: int,
    user_public_id: str,
    payload: RoleAssign,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    require_group_admin(db, group_id, user.id)
    target = db.query(User).filter_by(public_id=user_public_id).first()
    member = db.query(GroupMember).filter_by(group_id=group_id, user_id=target.id if target else -1).first()
    if member is None:
        raise HTTPException(status_code=404, detail="Group member not found")
    if member.is_admin:
        raise HTTPException(status_code=400, detail="Administrator permissions cannot be changed")
    role = None
    if payload.role_id is not None:
        role = db.query(Role).filter_by(id=payload.role_id, group_id=group_id).first()
        if role is None:
            raise HTTPException(status_code=404, detail="Role not found in this group")
    previous_role_id = member.role_id
    member.role_id = payload.role_id
    if previous_role_id != payload.role_id:
        group = db.get(WorkGroup, group_id)
        add_notification(
            db,
            member.user_id,
            "role_changed",
            "Вам изменилась роль",
            f"В группе «{group.name}» вам назначена роль «{role.name if role else 'Без роли'}».",
            {"group_id": group_id, "role_id": payload.role_id},
        )
    db.commit()
    return _member_out(db, member)


@router.post("/groups/{group_id}/invitations", status_code=status.HTTP_201_CREATED)
def create_invitation(
    group_id: int,
    payload: InviteCreate,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    member = require_group_member(db, group_id, user.id)
    if not member.is_admin:
        role = db.get(Role, member.role_id) if member.role_id is not None else None
        if role is None or "group.invite" not in role.permissions:
            raise HTTPException(status_code=403, detail="Missing permission: group.invite")
    recipient = db.query(User).filter_by(public_id=payload.user_id.upper()).first()
    if recipient is None:
        raise HTTPException(status_code=404, detail="User ID not found")
    if recipient.id == user.id:
        raise HTTPException(status_code=400, detail="You cannot invite yourself")
    if db.query(GroupMember).filter_by(group_id=group_id, user_id=recipient.id).first():
        raise HTTPException(status_code=409, detail="User is already in this group")
    duplicate = db.query(Invitation).filter_by(group_id=group_id, recipient_id=recipient.id, status="pending").first()
    if duplicate:
        raise HTTPException(status_code=409, detail="Invitation is already pending")
    invite = Invitation(group_id=group_id, sender_id=user.id, recipient_id=recipient.id)
    db.add(invite)
    db.commit()
    db.refresh(invite)
    return _invite_out(db, invite)


@router.get("/groups/{group_id}/chat/messages")
def list_group_chat_messages(
	group_id: int,
	db: Session = Depends(get_db),
	user: User = Depends(get_current_user),
):
	require_group_member(db, group_id, user.id)
	messages = db.query(GroupMessage).filter_by(group_id=group_id).order_by(GroupMessage.created_at).all()
	return [{
		"id": message.id,
		"group_id": message.group_id,
		"sender_id": db.get(User, message.sender_id).public_id,
		"sender_name": db.get(User, message.sender_id).name,
		"body": message.body,
		"created_at": message.created_at,
	} for message in messages]


@router.post("/groups/{group_id}/chat/messages", status_code=status.HTTP_201_CREATED)
def create_group_chat_message(
	group_id: int,
	payload: GroupMessageCreate,
	db: Session = Depends(get_db),
	user: User = Depends(get_current_user),
):
	require_group_member(db, group_id, user.id)
	group = db.get(WorkGroup, group_id)
	message = GroupMessage(group_id=group_id, sender_id=user.id, body=payload.body.strip())
	db.add(message)
	db.flush()
	mentioned_ids = set(payload.mentioned_user_ids)
	for public_id in mentioned_ids:
		target = db.query(User).filter_by(public_id=public_id.upper()).first()
		if target is None or target.id == user.id:
			continue
		if db.query(GroupMember).filter_by(group_id=group_id, user_id=target.id).first() is None:
			continue
		add_notification(
			db,
			target.id,
			"group_mention",
			"Вас упомянули в рабочем чате",
			f"{user.name} упомянул вас в чате группы «{group.name}».",
			{"group_id": group_id, "message_id": message.id},
		)
	db.commit()
	db.refresh(message)
	return {
		"id": message.id,
		"group_id": message.group_id,
		"sender_id": user.public_id,
		"sender_name": user.name,
		"body": message.body,
		"created_at": message.created_at,
	}


@router.get("/invitations")
def list_invitations(db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    invites = db.query(Invitation).filter(
        ((Invitation.recipient_id == user.id) | (Invitation.sender_id == user.id))
    ).order_by(Invitation.created_at.desc()).all()
    return [_invite_out(db, invite) for invite in invites]


@router.get("/groups/{group_id}/invitations")
def list_group_invitations(
    group_id: int,
    db: Session = Depends(get_db),
    user: User = Depends(get_current_user),
):
    require_group_member(db, group_id, user.id)
    invites = db.query(Invitation).filter_by(group_id=group_id, status="pending").order_by(Invitation.created_at.desc()).all()
    return [_invite_out(db, invite) for invite in invites]


def _respond_to_invitation(invitation_id: int, db: Session, user: User, accepted: bool):
    invite = db.get(Invitation, invitation_id)
    if invite is None or invite.recipient_id != user.id:
        raise HTTPException(status_code=404, detail="Invitation not found")
    if invite.status != "pending":
        raise HTTPException(status_code=409, detail="Invitation is no longer pending")
    if accepted:
        db.add(GroupMember(group_id=invite.group_id, user_id=user.id, is_admin=False))
        invite.status = "accepted"
    else:
        invite.status = "declined"
    db.commit()
    return _invite_out(db, invite)


@router.post("/invitations/{invitation_id}/accept")
def accept_invitation(invitation_id: int, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    return _respond_to_invitation(invitation_id, db, user, True)


@router.post("/invitations/{invitation_id}/decline")
def decline_invitation(invitation_id: int, db: Session = Depends(get_db), user: User = Depends(get_current_user)):
    return _respond_to_invitation(invitation_id, db, user, False)