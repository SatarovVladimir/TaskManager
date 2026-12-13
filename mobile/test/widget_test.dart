import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:office_task_tracker/models/workspace_models.dart';
import 'package:office_task_tracker/screens/auth_screen.dart';
import 'package:office_task_tracker/screens/task_chat_sheet.dart';
import 'package:office_task_tracker/screens/workspace_home_screen.dart';
import 'package:office_task_tracker/services/api_service.dart';

void main() {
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
}
