import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/workspace_models.dart';

class ApiException implements Exception {
  const ApiException(this.message, this.statusCode);

  final String message;
  final int statusCode;

  @override
  String toString() => message;
}

class ApiService {
  ApiService({String? baseUrl, http.Client? client})
      : baseUrl = (baseUrl ??
                const String.fromEnvironment(
                  'API_BASE_URL',
                  defaultValue: 'http://localhost:8000',
                ))
            .replaceFirst(RegExp(r'/$'), ''),
        _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;
  String? _token;

  void setToken(String? value) => _token = value;

  Future<JsonMap> _request(
    String method,
    String path, {
    JsonMap? body,
    bool authenticated = true,
  }) async {
    final request = http.Request(method, Uri.parse('$baseUrl$path'));
    request.headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    if (authenticated && _token != null) {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    late final http.Response response;
    try {
      final streamed = await _client.send(request);
      response = await http.Response.fromStream(streamed);
    } catch (_) {
      throw const ApiException('Не удалось соединиться с сервером', 0);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var message = 'Ошибка соединения с сервером (${response.statusCode})';
      if (response.body.isNotEmpty) {
        try {
          final data = jsonDecode(response.body);
          if (data is Map && data['detail'] is String) {
            message = data['detail'] as String;
          }
        } on FormatException {
          message = response.body;
        }
      }
      throw ApiException(message, response.statusCode);
    }
    if (response.body.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(response.body);
    return decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{'items': decoded};
  }

  Future<AuthResult> register({
    required String name,
    required String email,
    required String password,
    String? initialGroupName,
  }) async {
    final data = await _request(
      'POST',
      '/auth/register',
      authenticated: false,
      body: {
        'name': name,
        'email': email,
        'password': password,
        'initial_group_name': initialGroupName,
      },
    );
    final result = AuthResult.fromJson(data);
    setToken(result.token);
    return result;
  }

  Future<AuthResult> login(
      {required String email, required String password}) async {
    final data = await _request(
      'POST',
      '/auth/login',
      authenticated: false,
      body: {'email': email, 'password': password},
    );
    final result = AuthResult.fromJson(data);
    setToken(result.token);
    return result;
  }

  Future<AppUser> currentUser() async =>
      AppUser.fromJson(await _request('GET', '/auth/me'));

  Future<AppUser> updateProfile({
    required String name,
    required String email,
    required List<String> workEmails,
    required String? phone,
    required String? position,
    required String? department,
  }) async =>
      AppUser.fromJson(await _request(
        'PATCH',
        '/auth/me',
        body: {
          'name': name,
          'email': email,
          'work_emails': workEmails,
          'phone': phone,
          'position': position,
          'department': department,
        },
      ));

  Future<AppUser> publicProfile(String publicId) async =>
      AppUser.fromJson(await _request('GET', '/auth/users/$publicId'));

  Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    await _request(
      'POST',
      '/auth/me/password',
      body: {'old_password': oldPassword, 'new_password': newPassword},
    );
  }

  Future<List<T>> _list<T>(String path, T Function(JsonMap) parse) async {
    final data = await _request('GET', path);
    final items = data['items'] as List<dynamic>;
    return items.map((item) => parse(item as JsonMap)).toList();
  }

  Future<List<WorkGroup>> groups() => _list('/groups', WorkGroup.fromJson);

  Future<WorkGroup> createGroup(String name) async => WorkGroup.fromJson(
        await _request('POST', '/groups', body: {'name': name}),
      );

  Future<List<GroupMember>> groupMembers(int groupId) =>
      _list('/groups/$groupId/members', GroupMember.fromJson);

  Future<void> removeGroupMember(int groupId, String userId) async {
    await _request('DELETE', '/groups/$groupId/members/$userId');
  }

  Future<List<GroupRole>> roles(int groupId) =>
      _list('/groups/$groupId/roles', GroupRole.fromJson);

  Future<GroupRole> createRole(
    int groupId,
    String name,
    List<String> permissions,
  ) async =>
      GroupRole.fromJson(await _request(
        'POST',
        '/groups/$groupId/roles',
        body: {'name': name, 'permissions': permissions},
      ));

  Future<GroupRole> updateRole(
    int groupId,
    int roleId,
    String name,
    List<String> permissions,
  ) async =>
      GroupRole.fromJson(await _request(
        'PATCH',
        '/groups/$groupId/roles/$roleId',
        body: {'name': name, 'permissions': permissions},
      ));

  Future<void> deleteRole(int groupId, int roleId) async {
    await _request('DELETE', '/groups/$groupId/roles/$roleId');
  }

  Future<void> assignRole(int groupId, String userId, int? roleId) async {
    await _request(
      'PUT',
      '/groups/$groupId/members/$userId/role',
      body: {'role_id': roleId},
    );
  }

  Future<GroupInvitation> inviteToGroup(int groupId, String userId) async =>
      GroupInvitation.fromJson(await _request(
        'POST',
        '/groups/$groupId/invitations',
        body: {'user_id': userId},
      ));

  Future<List<GroupInvitation>> invitations() =>
      _list('/invitations', GroupInvitation.fromJson);

  Future<List<GroupChatMessage>> groupChatMessages(int groupId) =>
      _list('/groups/$groupId/chat/messages', GroupChatMessage.fromJson);

  Future<GroupChatMessage> sendGroupChatMessage(
    int groupId,
    String body,
    List<String> mentionedUserIds,
  ) async =>
      GroupChatMessage.fromJson(await _request(
        'POST',
        '/groups/$groupId/chat/messages',
        body: {
          'body': body,
          'mentioned_user_ids': mentionedUserIds,
        },
      ));

  Future<void> respondToInvitation(int invitationId,
      {required bool accept}) async {
    final action = accept ? 'accept' : 'decline';
    await _request('POST', '/invitations/$invitationId/$action');
  }

  Future<NotificationFeed> notifications() async =>
      NotificationFeed.fromJson(await _request('GET', '/notifications'));

  Future<void> markNotificationRead(int notificationId) async {
    await _request('POST', '/notifications/$notificationId/read');
  }

  Future<void> deleteNotification(int notificationId) async {
    await _request('DELETE', '/notifications/$notificationId');
  }

  Future<void> markAllNotificationsRead() async {
    await _request('POST', '/notifications/read-all');
  }

  Future<List<ProjectSummary>> projects(int groupId) =>
      _list('/groups/$groupId/projects', ProjectSummary.fromJson);

  Future<ProjectSummary> createProject(
    int groupId,
    String name,
    String description,
  ) async =>
      ProjectSummary.fromJson(await _request(
        'POST',
        '/groups/$groupId/projects',
        body: {'name': name, 'description': description},
      ));

  Future<List<ProjectMember>> projectMembers(int projectId) =>
      _list('/projects/$projectId/members', ProjectMember.fromJson);

  Future<ProjectMember> addProjectMember(int projectId, String userId) async =>
      ProjectMember.fromJson(await _request(
        'POST',
        '/projects/$projectId/members',
        body: {'user_id': userId},
      ));

  Future<void> removeProjectMember(int projectId, String userId) async {
    await _request('DELETE', '/projects/$projectId/members/$userId');
  }

  Future<List<WorkTask>> tasks(int projectId) =>
      _list('/projects/$projectId/tasks', WorkTask.fromJson);

  Future<WorkTask> createTask(
    int projectId, {
    required String title,
    required String description,
    required String status,
    required DateTime? deadline,
    String? assigneeId,
  }) async =>
      WorkTask.fromJson(await _request(
        'POST',
        '/projects/$projectId/tasks',
        body: {
          'title': title,
          'description': description,
          'status': status,
          'deadline': deadline?.toUtc().toIso8601String(),
          'assignee_id': assigneeId,
        },
      ));

  Future<WorkTask> updateTask(
    int taskId, {
    required String title,
    required String description,
    required DateTime? deadline,
    String? assigneeId,
  }) async =>
      WorkTask.fromJson(await _request(
        'PATCH',
        '/tasks/$taskId',
        body: {
          'title': title,
          'description': description,
          'deadline': deadline?.toUtc().toIso8601String(),
          'assignee_id': assigneeId,
        },
      ));

  Future<void> deleteTask(int taskId) async {
    await _request('DELETE', '/tasks/$taskId');
  }

  Future<WorkTask> publishTask(int taskId) async =>
      WorkTask.fromJson(await _request('POST', '/tasks/$taskId/publish'));

  Future<WorkTask> reviewTask(int taskId, {required bool approve}) async =>
      WorkTask.fromJson(await _request(
        'POST',
        '/tasks/$taskId/review',
        body: {'decision': approve ? 'approve' : 'return'},
      ));

  Future<List<TaskMessage>> taskMessages(int taskId) =>
      _list('/tasks/$taskId/messages', TaskMessage.fromJson);

  Future<TaskMessage> sendTaskMessage(int taskId, String body) async =>
      TaskMessage.fromJson(await _request(
        'POST',
        '/tasks/$taskId/messages',
        body: {'body': body},
      ));
}
