import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:office_task_tracker/models/workspace_models.dart';
import 'package:office_task_tracker/screens/auth_screen.dart';
import 'package:office_task_tracker/screens/member_profile_screen.dart';
import 'package:office_task_tracker/screens/task_chat_sheet.dart';
import 'package:office_task_tracker/screens/workspace_home_screen.dart';
import 'package:office_task_tracker/services/api_service.dart';
import 'package:office_task_tracker/widgets/russian_phone_formatter.dart';

void main() {
  test('Russian phone formatter normalizes a ten digit number', () {
    const formatter = RussianPhoneFormatter();
    const empty = TextEditingValue();
    final formatted = formatter.formatEditUpdate(
      empty,
      const TextEditingValue(text: '9890845903'),
    );

    expect(formatted.text, '+7 (989)-084-59-03');
  });

  test('Russian phone formatter accepts a full number starting with 8', () {
    const formatter = RussianPhoneFormatter();
    const empty = TextEditingValue();
    final formatted = formatter.formatEditUpdate(
      empty,
      const TextEditingValue(text: '89991234567'),
    );

    expect(formatted.text, '+7 (999)-123-45-67');
  });

  test('Russian phone formatter limits numbers to ten national digits', () {
    const formatter = RussianPhoneFormatter();
    const empty = TextEditingValue();
    final formatted = formatter.formatEditUpdate(
      empty,
      const TextEditingValue(text: '9890845903809354'),
    );

    expect(formatted.text, '+7 (989)-084-59-03');
  });

  testWidgets('registration sends credentials to backend and receives token',
      (tester) async {
    String? sentBody;
    Map<String, String>? authenticatedHeaders;
    final api = ApiService(
      baseUrl: 'http://api.test',
      client: MockClient((request) async {
        if (request.url.path == '/auth/register') {
          sentBody = request.body;
          return http.Response(
            jsonEncode({
              'access_token': 'test-token',
              'token_type': 'bearer',
              'user': {
                'id': 1,
                'public_id': 'USR-AB12CD34',
                'name': 'Иван Иванов',
                'email': 'ivan@example.com',
              },
            }),
            201,
            headers: {'content-type': 'application/json'},
          );
        }
        authenticatedHeaders = request.headers;
        return http.Response(
          jsonEncode({
            'id': 1,
            'public_id': 'USR-AB12CD34',
            'name': 'Иван Иванов',
            'email': 'ivan@example.com',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    AuthResult? authenticated;
    await tester.pumpWidget(MaterialApp(
      home: AuthScreen(
        api: api,
        onAuthenticated: (result) async => authenticated = result,
      ),
    ));

    await tester.enterText(find.byKey(const Key('auth-name')), 'Иван Иванов');
    await tester.enterText(
        find.byKey(const Key('auth-email')), 'ivan@example.com');
    await tester.enterText(
        find.byKey(const Key('auth-password')), 'secure-pass-123');
    await tester.enterText(
        find.byKey(const Key('auth-group')), 'Команда продукта');
    await tester.tap(find.byKey(const Key('auth-submit')));
    await tester.pumpAndSettle();

    expect(authenticated?.user.userId, 'USR-AB12CD34');
    final request = jsonDecode(sentBody!) as Map<String, dynamic>;
    expect(request['initial_group_name'], 'Команда продукта');
    await api.currentUser();
    expect(authenticatedHeaders?['authorization'], 'Bearer test-token');
  });

  testWidgets('login mode only asks for email and password', (tester) async {
    final api = ApiService(
      baseUrl: 'http://api.test',
      client: MockClient((request) async => http.Response('{}', 200)),
    );
    await tester.pumpWidget(MaterialApp(
      home: AuthScreen(api: api, onAuthenticated: (_) async {}),
    ));
    await tester.tap(find.text('Вход'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('auth-name')), findsNothing);
    expect(find.byKey(const Key('auth-email')), findsOneWidget);
    expect(find.byKey(const Key('auth-password')), findsOneWidget);
  });

  testWidgets('task chat sends a message to the backend', (tester) async {
    final messages = <Map<String, dynamic>>[];
    final api = ApiService(
      baseUrl: 'http://api.test',
      client: MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(jsonEncode(messages), 200);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final message = {
          'id': 1,
          'task_id': 7,
          'sender_id': 'USR-AB12CD34',
          'sender_name': 'Иван Иванов',
          'body': body['body'],
          'created_at': '2026-12-12T10:00:00Z',
        };
        messages.add(message);
        return http.Response(jsonEncode(message), 201);
      }),
    )..setToken('test-token');

    const user = AppUser(
      id: 1,
      userId: 'USR-AB12CD34',
      name: 'Иван Иванов',
      email: 'ivan@example.com',
    );
    const task = WorkTask(
      id: 7,
      projectId: 3,
      title: 'Подготовить отчёт',
      description: '',
      status: 'in_progress',
      assigneeId: 'USR-AB12CD34',
      assigneeName: 'Иван Иванов',
      createdBy: 'USR-5EF60A12',
      createdByName: 'Анна Смирнова',
      deadline: null,
      assignedToMe: true,
      issuedByMe: false,
      isOverdue: false,
    );

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 500,
          height: 700,
          child: TaskChatSheet(api: api, task: task, currentUser: user),
        ),
      ),
    ));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const Key('task-chat-input')), 'Готово к проверке');
    await tester.tap(find.byKey(const Key('task-chat-send')));
    await tester.pumpAndSettle();

    expect(find.text('Готово к проверке'), findsOneWidget);
    expect(messages.single['body'], 'Готово к проверке');
  });

  testWidgets('group and project tab controllers survive navigation',
      (tester) async {
    final api = ApiService(
      baseUrl: 'http://api.test',
      client: MockClient((request) async {
        final Object response = switch (request.url.path) {
          '/groups/9/members' => [
              {
                'user_id': 'USR-AB12CD34',
                'name': 'Администратор',
                'email': 'admin@example.com',
                'is_admin': true,
                'role': null,
              }
            ],
          '/groups/9/roles' => <dynamic>[],
          '/groups/9/projects' => [
              {
                'id': 8,
                'group_id': 9,
                'name': 'План релиза',
                'description': '',
                'is_member': true,
              }
            ],
          '/projects/8/tasks' => <dynamic>[],
          '/projects/8/members' => [
              {
                'user_id': 'USR-AB12CD34',
                'name': 'Администратор',
                'email': 'admin@example.com',
              }
            ],
          _ => <dynamic>[],
        };
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    )..setToken('test-token');

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GroupDetailScreen(
          api: api,
          group: const WorkGroup(
            id: 9,
            name: 'Команда продукта',
            isAdmin: true,
            memberCount: 1,
          ),
          user: const AppUser(
            id: 1,
            userId: 'USR-AB12CD34',
            name: 'Администратор',
            email: 'admin@example.com',
          ),
          onChanged: () async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('ID группы 9'), findsOneWidget);

    await tester.tap(find.text('Проекты'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('План релиза'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Участники'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Назад к проектам'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Роли'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('member profile hides invites when the role lacks permission',
      (tester) async {
    var canInvite = false;
    final api = ApiService(
      baseUrl: 'http://api.test',
      client: MockClient((request) async {
        final Object response = request.url.path == '/groups'
            ? [
                {
                  'id': 9,
                  'name': 'Команда продукта',
                  'is_admin': false,
                  'can_invite': canInvite,
                  'member_count': 2,
                }
              ]
            : {
                'id': 2,
                'public_id': 'USR-AB12CD34',
                'name': 'Участник',
                'email': 'member@example.com',
              };
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    )..setToken('test-token');
    const member = GroupMember(
      userId: 'USR-AB12CD34',
      name: 'Участник',
      email: 'member@example.com',
      isAdmin: false,
      role: null,
    );

    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('profile-no-invite'),
      home: MemberProfileScreen(api: api, member: member),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invite-from-profile')), findsNothing);
  });

  testWidgets('group invitation dialog limits IDs to its fixed format',
      (tester) async {
    var canInvite = false;
    Map<String, dynamic>? sentInvitation;
    final requestPaths = <String>[];
    final api = ApiService(
      baseUrl: 'http://api.test',
      client: MockClient((request) async {
        requestPaths.add('${request.method} ${request.url.path}');
        if (request.method == 'POST') {
          sentInvitation = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 1,
              'group_id': 9,
              'group_name': 'Команда продукта',
              'sender_id': 'USR-AB12CD34',
              'sender_name': 'Участник',
              'recipient_id': 'USR-1234ABCD',
              'recipient_name': 'Новый участник',
              'status': 'pending',
            }),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        final Object response = switch (request.url.path) {
          '/groups/9/members' => [
              {
                'user_id': 'USR-AB12CD34',
                'name': 'Участник',
                'email': 'member@example.com',
                'is_admin': false,
                'role': {
                  'id': 3,
                  'name': 'Участник',
                  'permissions': canInvite ? ['group.invite'] : ['task.edit'],
                },
              }
            ],
          _ => <dynamic>[],
        };
        return http.Response(
          jsonEncode(response),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    )..setToken('test-token');
    const user = AppUser(
      id: 1,
      userId: 'USR-AB12CD34',
      name: 'Участник',
      email: 'member@example.com',
    );
    const group = WorkGroup(
      id: 9,
      name: 'Команда продукта',
      isAdmin: false,
      memberCount: 1,
    );

    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('group-no-invite'),
      home: Scaffold(
        body: GroupDetailScreen(
          api: api,
          group: group,
          user: user,
          onChanged: () async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invite-group-member')), findsNothing);

    canInvite = true;
    await tester.pumpWidget(MaterialApp(
      key: const ValueKey('group-can-invite'),
      home: Scaffold(
        body: GroupDetailScreen(
          api: api,
          group: group,
          user: user,
          onChanged: () async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(
        requestPaths,
        containsAll([
          'GET /groups/9/members',
          'GET /groups/9/roles',
          'GET /groups/9/projects',
        ]));
    expect(find.byKey(const Key('invite-group-member')), findsOneWidget);
    await tester.tap(find.byKey(const Key('invite-group-member')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('invite-user-id')),
      'ab12cd34abcdef',
    );
    await tester.pump();
    final idField = tester.widget<TextField>(
      find.byKey(const Key('invite-user-id')),
    );
    expect(idField.controller!.text, 'ab12cd34');
    await tester.tap(find.byKey(const Key('send-invite')));
    await tester.pumpAndSettle();

    expect(requestPaths, contains('POST /groups/9/invitations'));
    expect(sentInvitation?['user_id'], 'USR-AB12CD34');
  });
}
