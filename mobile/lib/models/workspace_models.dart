typedef JsonMap = Map<String, dynamic>;

class AuthResult {
  const AuthResult({required this.token, required this.user});

  final String token;
  final AppUser user;

  factory AuthResult.fromJson(JsonMap json) => AuthResult(
        token: json['access_token'] as String,
        user: AppUser.fromJson(json['user'] as JsonMap),
      );
}

class AppUser {
  const AppUser({
    required this.id,
    required this.userId,
    required this.name,
    required this.email,
    this.workEmails = const [],
    this.phone,
    this.position,
    this.department,
  });

  final int id;
  final String userId;
  final String name;
  final String email;
  final List<String> workEmails;
  final String? phone;
  final String? position;
  final String? department;

  factory AppUser.fromJson(JsonMap json) => AppUser(
        id: json['id'] as int,
        userId: json['public_id'] as String,
        name: json['name'] as String,
        email: json['email'] as String,
        workEmails: List<String>.from(json['work_emails'] as List? ?? const []),
        phone: json['phone'] as String?,
        position: json['position'] as String?,
        department: json['department'] as String?,
      );
}

class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.payload,
    required this.isRead,
    required this.createdAt,
  });

  final int id;
  final String type;
  final String title;
  final String body;
  final JsonMap payload;
  final bool isRead;
  final DateTime createdAt;

  factory NotificationItem.fromJson(JsonMap json) => NotificationItem(
        id: json['id'] as int,
        type: json['type'] as String,
        title: json['title'] as String,
        body: json['body'] as String,
        payload: Map<String, dynamic>.from(json['payload'] as Map),
        isRead: json['is_read'] as bool,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

class NotificationFeed {
  const NotificationFeed({required this.items, required this.unreadCount});

  final List<NotificationItem> items;
  final int unreadCount;

  factory NotificationFeed.fromJson(JsonMap json) => NotificationFeed(
        items: (json['items'] as List)
            .map((item) => NotificationItem.fromJson(item as JsonMap))
            .toList(),
        unreadCount: json['unread_count'] as int,
      );
}

class WorkGroup {
  const WorkGroup({
    required this.id,
    required this.name,
    required this.isAdmin,
    required this.memberCount,
    this.canInvite = false,
  });

  final int id;
  final String name;
  final bool isAdmin;
  final int memberCount;
  final bool canInvite;

  factory WorkGroup.fromJson(JsonMap json) => WorkGroup(
        id: json['id'] as int,
        name: json['name'] as String,
        isAdmin: json['is_admin'] as bool,
        memberCount: json['member_count'] as int,
        canInvite: json['can_invite'] as bool? ?? false,
      );
}

class GroupRole {
  const GroupRole({
    required this.id,
    required this.name,
    required this.permissions,
  });

  final int id;
  final String name;
  final List<String> permissions;

  factory GroupRole.fromJson(JsonMap json) => GroupRole(
        id: json['id'] as int,
        name: json['name'] as String,
        permissions: List<String>.from(json['permissions'] as List),
      );
}

class GroupMember {
  const GroupMember({
    required this.userId,
    required this.name,
    required this.email,
    required this.isAdmin,
    required this.role,
  });

  final String userId;
  final String name;
  final String email;
  final bool isAdmin;
  final GroupRole? role;

  List<String> get permissions => role?.permissions ?? const [];

  factory GroupMember.fromJson(JsonMap json) => GroupMember(
        userId: json['user_id'] as String,
        name: json['name'] as String,
        email: json['email'] as String,
        isAdmin: json['is_admin'] as bool,
        role: json['role'] == null
            ? null
            : GroupRole.fromJson(json['role'] as JsonMap),
      );
}

class GroupInvitation {
  const GroupInvitation({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.senderId,
    required this.senderName,
    required this.recipientId,
    required this.recipientName,
    required this.status,
  });

  final int id;
  final int groupId;
  final String groupName;
  final String senderId;
  final String senderName;
  final String recipientId;
  final String recipientName;
  final String status;

  bool isIncomingFor(String userId) => recipientId == userId;

  factory GroupInvitation.fromJson(JsonMap json) => GroupInvitation(
        id: json['id'] as int,
        groupId: json['group_id'] as int,
        groupName: json['group_name'] as String,
        senderId: json['sender_id'] as String,
        senderName: json['sender_name'] as String,
        recipientId: json['recipient_id'] as String,
        recipientName: json['recipient_name'] as String,
        status: json['status'] as String,
      );
}

class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.groupId,
    required this.name,
    required this.description,
    required this.isMember,
  });

  final int id;
  final int groupId;
  final String name;
  final String description;
  final bool isMember;

  factory ProjectSummary.fromJson(JsonMap json) => ProjectSummary(
        id: json['id'] as int,
        groupId: json['group_id'] as int,
        name: json['name'] as String,
        description: json['description'] as String,
        isMember: json['is_member'] as bool,
      );
}

class ProjectMember {
  const ProjectMember({
    required this.userId,
    required this.name,
    required this.email,
  });

  final String userId;
  final String name;
  final String email;

  factory ProjectMember.fromJson(JsonMap json) => ProjectMember(
        userId: json['user_id'] as String,
        name: json['name'] as String,
        email: json['email'] as String,
      );
}

class GroupChatMessage {
  const GroupChatMessage({
    required this.id,
    required this.groupId,
    required this.senderId,
    required this.senderName,
    required this.body,
    required this.createdAt,
  });

  final int id;
  final int groupId;
  final String senderId;
  final String senderName;
  final String body;
  final DateTime createdAt;

  factory GroupChatMessage.fromJson(JsonMap json) => GroupChatMessage(
        id: json['id'] as int,
        groupId: json['group_id'] as int,
        senderId: json['sender_id'] as String,
        senderName: json['sender_name'] as String,
        body: json['body'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

class WorkTask {
  const WorkTask({
    required this.id,
    required this.projectId,
    required this.title,
    required this.description,
    required this.status,
    required this.assigneeId,
    required this.assigneeName,
    required this.createdBy,
    required this.createdByName,
    required this.deadline,
    required this.assignedToMe,
    required this.issuedByMe,
    required this.isOverdue,
  });

  final int id;
  final int projectId;
  final String title;
  final String description;
  final String status;
  final String? assigneeId;
  final String? assigneeName;
  final String createdBy;
  final String createdByName;
  final DateTime? deadline;
  final bool assignedToMe;
  final bool issuedByMe;
  final bool isOverdue;

  factory WorkTask.fromJson(JsonMap json) => WorkTask(
        id: json['id'] as int,
        projectId: json['project_id'] as int,
        title: json['title'] as String,
        description: json['description'] as String,
        status: json['status'] as String,
        assigneeId: json['assignee_id'] as String?,
        assigneeName: json['assignee_name'] as String?,
        createdBy: json['created_by'] as String,
        createdByName: json['created_by_name'] as String,
        deadline: json['deadline'] == null
            ? null
            : DateTime.parse(json['deadline'] as String),
        assignedToMe: json['assigned_to_me'] as bool,
        issuedByMe: json['issued_by_me'] as bool,
        isOverdue: json['is_overdue'] as bool,
      );
}

class TaskMessage {
  const TaskMessage({
    required this.id,
    required this.taskId,
    required this.senderId,
    required this.senderName,
    required this.body,
    required this.createdAt,
  });

  final int id;
  final int taskId;
  final String senderId;
  final String senderName;
  final String body;
  final DateTime createdAt;

  factory TaskMessage.fromJson(JsonMap json) => TaskMessage(
        id: json['id'] as int,
        taskId: json['task_id'] as int,
        senderId: json['sender_id'] as String,
        senderName: json['sender_name'] as String,
        body: json['body'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}
