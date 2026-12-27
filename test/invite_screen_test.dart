import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/providers/locale_provider.dart';
import 'package:mi_despensa_app/screens/auth/invite_screen.dart';
import 'package:mi_despensa_app/services/auth_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services_and_providers_test.dart'
    show FakeAuthService, FakeFirestoreService;

AppUser _user(String email) => AppUser(
      uid: 'leo',
      email: email,
      role: UserRole.viewer,
      assignedRestaurants: const [],
    );

class _Auth extends FakeAuthService {
  final attempts = <(String, String)>[];

  @override
  Future<AppUser> signInWithEmailAndPassword(
      String email, String password) async {
    attempts.add((email, password));
    return _user(email);
  }
}

void main() {
  const invite = Invite(
    companyId: 'c1',
    companyName: 'Grupo',
    venueId: 'r1',
    venueName: 'Bar',
    role: UserRole.employee,
    email: 'leo@x.com',
    invitedBy: 'u',
  );
  late _Auth auth;
  late FakeFirestoreService firestore;
  late AppConfigProvider config;
  late List<Map<String, dynamic>> requests;

  Future<void> pumpInvite(
    WidgetTester tester, {
    bool hasAccount = false,
    String? problem,
    String? signedInAs,
    bool cancelled = false,
  }) async {
    SharedPreferences.setMockInitialValues({'app_language': 'es'});
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    auth = _Auth();
    firestore = FakeFirestoreService();
    firestore.restaurants['r1'] = Restaurant(
      id: 'r1',
      name: 'Bar',
      address: '',
      ownerId: 'u',
      companyId: 'c1',
      assignedUsers: const ['u'],
      userRoles: {'u': UserRole.owner.toString()},
    );
    if (!cancelled) await firestore.createInvites([invite]);
    config = AppConfigProvider(auth, firestore);
    requests = [];
    Future<http.Response> answer(http.Request request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      requests.add(body);
      if (problem != null && body['action'] == 'info') {
        return http.Response('{"result":"$problem"}', 410);
      }
      return http.Response(
          jsonEncode({
            'result': 'ok',
            'email': 'leo@x.com',
            'invites': [invite.id],
            'places': ['Bar'],
            'role': 'UserRole.employee',
            'hasAccount': hasAccount,
          }),
          200);
    }

    if (signedInAs != null) await config.syncAfterAuth(_user(signedInAs));
    await http.runWithClient(() async {
      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: config),
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
          Provider<AuthService>.value(value: auth),
        ],
        child: const MaterialApp(
            home: InviteGate(link: 'a.b', child: Text('DENTRO'))),
      ));
      await tester.pumpAndSettle();
    }, () => MockClient(answer));
  }

  Future<void> press(WidgetTester tester, String label) async {
    await http.runWithClient(() async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    },
        () => MockClient((request) async {
              requests.add(jsonDecode(request.body) as Map<String, dynamic>);
              return http.Response('{"result":"ok"}', 200);
            }));
  }

  Finder field(String key) => find.descendant(
      of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));

  testWidgets('elige su contraseña y entra directo al local', (tester) async {
    await pumpInvite(tester);
    expect(find.text('Te invitaron a Bar'), findsOneWidget);
    expect(find.textContaining('Empleado'), findsOneWidget);
    expect(find.text('leo@x.com'), findsOneWidget);

    await press(tester, 'Entrar');
    expect(requests, hasLength(1), reason: 'falta el nombre y la contraseña');

    await tester.enterText(field('name'), 'Leo');
    await tester.enterText(field('password'), 'secreta1');
    await press(tester, 'Entrar');
    expect(requests.last, {
      'action': 'accept',
      'invite': 'a.b',
      'name': 'Leo',
      'password': 'secreta1',
    });
    expect(auth.attempts, [('leo@x.com', 'secreta1')]);
    expect(firestore.invites, isEmpty);
    expect(config.selectedRestaurant?.id, 'r1');
    expect(config.roleForRestaurant('r1'), UserRole.employee);
    expect(find.text('DENTRO'), findsOneWidget);
  });

  testWidgets('con cuenta solo pide la contraseña y no crea otra',
      (tester) async {
    await pumpInvite(tester, hasAccount: true);
    expect(field('name'), findsNothing);
    await tester.enterText(field('password'), 'secreta1');
    await press(tester, 'Entrar');
    expect(requests.map((request) => request['action']), ['info']);
    expect(config.selectedRestaurant?.id, 'r1');
    expect(find.text('DENTRO'), findsOneWidget);
  });

  testWidgets('con su sesión abierta acepta sin contraseña', (tester) async {
    await pumpInvite(tester, hasAccount: true, signedInAs: 'leo@x.com');
    expect(field('password'), findsNothing);
    await press(tester, 'Entrar');
    expect(config.selectedRestaurant?.id, 'r1');
  });

  testWidgets('avisa si está abierta otra cuenta', (tester) async {
    await pumpInvite(tester, signedInAs: 'ana@x.com');
    expect(find.text('Esta invitación es para otro correo'), findsOneWidget);
    await press(tester, 'Quedarme en esta cuenta');
    expect(find.text('DENTRO'), findsOneWidget);
    expect(firestore.invites, isNotEmpty);
  });

  testWidgets('un enlace vencido se puede pedir de nuevo', (tester) async {
    await pumpInvite(tester, problem: 'expired');
    await press(tester, 'Enviarme otro enlace');
    expect(requests.last['action'], 'resend');
    expect(find.textContaining('Te enviamos otro enlace'), findsOneWidget);
  });

  testWidgets('explica si la invitación se canceló', (tester) async {
    await pumpInvite(tester, hasAccount: true, cancelled: true);
    await tester.enterText(field('password'), 'secreta1');
    await press(tester, 'Entrar');
    expect(find.textContaining('ya no está disponible'), findsOneWidget);
    await press(tester, 'Ir a KartaCore');
    expect(find.text('DENTRO'), findsOneWidget);
  });
}
