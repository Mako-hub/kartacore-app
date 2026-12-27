import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/services/invite_mailer.dart';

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

  Future<bool> send(
    Future<http.Response> Function(http.Request) answer, {
    String? token = 'a.b.c',
  }) =>
      http.runWithClient(
        () => emailInvites([invite], token: token, languageCode: 'it'),
        () => MockClient(answer),
      );

  test('pide el correo de la invitación en el idioma de quien invita',
      () async {
    late http.Request request;
    final sent = await send((r) async {
      request = r;
      return http.Response('{"result":"sent"}', 200);
    });
    expect(sent, isTrue);
    expect(request.url.toString(), '${appUrl}invitar.php');
    expect(jsonDecode(request.body), {
      'token': 'a.b.c',
      'lang': 'it',
      'invites': ['r1_leo@x.com'],
    });
  });

  test('avisa que no salió si el servidor falla o no hay conexión', () async {
    expect(await send((_) async => http.Response('', 502)), isFalse);
    expect(await send((_) async => http.Response('<html>', 200)), isFalse);
    expect(await send((_) async => throw http.ClientException('x')), isFalse);
  });

  test('sin sesión no llama al servidor', () async {
    expect(
        await send((_) async => fail('no debe llamar'), token: null), isFalse);
  });
}
