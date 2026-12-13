import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:office_task_tracker/models/workspace_models.dart';
import 'package:office_task_tracker/screens/auth_screen.dart';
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
}
