import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/providers/app_config_provider.dart';
import 'package:mi_despensa_app/providers/locale_provider.dart';
import 'package:mi_despensa_app/widgets/welcome_no_venue.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'services_and_providers_test.dart'
    show FakeAuthService, FakeFirestoreService;

void main() {
  late FakeFirestoreService firestore;
  late AppConfigProvider boss;
  late AppConfigProvider config;

  AppUser person(String name) => AppUser(
        uid: name,
        name: name,
        email: '$name@test.com',
        role: UserRole.viewer,
        assignedRestaurants: [],
      );

  /// El hotel tiene dueño; Ana recién entra y no está en ningún lado.
  setUp(() async {
    SharedPreferences.setMockInitialValues({'app_language': 'es'});
    firestore = FakeFirestoreService();
    boss = AppConfigProvider(FakeAuthService(), firestore);
    firestore.users['jefe'] = person('jefe');
    await boss.syncAfterAuth(person('jefe'));
    await boss.createCompany('Grupo');
    await boss.createVenue(boss.companies.single.id,
        name: 'Hotel', address: 'Calle 1');
    config = AppConfigProvider(FakeAuthService(), firestore);
    firestore.users['ana'] = person('ana');
  });

  Future<void> invite(String email) =>
      boss.invite(email, roles: {boss.venues.single.id: UserRole.employee});

  Future<void> pump(WidgetTester tester,
      {Size size = const Size(1300, 800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await config.syncAfterAuth(person('ana'));
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: config),
        ChangeNotifierProvider(create: (_) => LocaleProvider()),
      ],
      child: const MaterialApp(home: Scaffold(body: WelcomeNoVenue())),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('con una invitación no se ofrece crear una empresa',
      (tester) async {
    await invite('ana@test.com');
    await pump(tester);
    expect(config.canCreateCompany, isFalse);
    expect(find.text('Quiero crear mi empresa'), findsNothing);

    await tap(tester, 'Te invitaron a Hotel');
    await tap(tester, 'Aceptar');
    expect(config.venues.single.name, 'Hotel');
  });

  testWidgets('al rechazarla se puede crear la propia', (tester) async {
    await invite('ana@test.com');
    await pump(tester);
    await tap(tester, 'Te invitaron a Hotel');
    await tap(tester, 'Rechazar');
    expect(find.text('Quiero crear mi empresa'), findsOneWidget);
  });

  testWidgets('sin invitación dice para qué correo buscó, y la encuentra luego',
      (tester) async {
    await invite('anna@test.com');
    await pump(tester, size: const Size(360, 640));
    await tap(tester, 'Me invitaron');
    expect(find.textContaining('ana@test.com'), findsOneWidget);
    expect(find.text('Quiero crear mi empresa'), findsNothing);
    expect(find.text('Entrar con otro correo'), findsOneWidget);

    await invite('ana@test.com');
    await tap(tester, 'Buscar de nuevo');
    expect(find.text('Te invitaron a Hotel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('si la invitación llega justo antes, no deja crear otra empresa',
      (tester) async {
    await pump(tester);
    await invite('ana@test.com');
    await tap(tester, 'Quiero crear mi empresa');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Te invitaron a Hotel'), findsOneWidget);
  });
}
