import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mi_despensa_app/models/data_models.dart';

/// Dirección de la web, que también va en el mensaje para la persona invitada.
const String appUrl = 'https://kartacore.makotech.ch/';

/// Pide a la web (`web/invitar.php`) que mande por correo [invites], ya
/// creadas. Devuelve false si no salió: queda copiar el mensaje a mano.
Future<bool> emailInvites(
  List<Invite> invites, {
  required String? token,
  required String languageCode,
}) async {
  if (token == null) return false;
  try {
    final response = await http
        .post(
          Uri.parse('${appUrl}invitar.php'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'token': token,
            'lang': languageCode,
            'invites': [for (final invite in invites) invite.id],
          }),
        )
        .timeout(const Duration(seconds: 25));
    // Un servidor sin el archivo puede contestar otra cosa con 200.
    if (response.statusCode == 200 && response.body.contains('"sent"')) {
      return true;
    }
    debugPrint('Invitación sin correo: ${response.statusCode}');
  } catch (e) {
    debugPrint('Invitación sin correo: $e');
  }
  return false;
}
