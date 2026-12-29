import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mi_despensa_app/models/data_models.dart';
import 'package:mi_despensa_app/services/invite_mailer.dart';

/// Lo que dice el enlace del correo de invitación.
class InviteLinkInfo {
  final String email;
  final List<String> inviteIds;
  final String place;

  /// Null si el rol cambia de un local a otro.
  final UserRole? role;

  /// Si ya tiene cuenta con el correo confirmado: solo falta que entre.
  final bool hasAccount;

  const InviteLinkInfo({
    required this.email,
    required this.inviteIds,
    required this.place,
    required this.role,
    required this.hasAccount,
  });
}

/// El servidor no aceptó el enlace. [code]: `expired`, `link`, `limit`…
class InviteLinkException implements Exception {
  final String code;

  const InviteLinkException(this.code);

  @override
  String toString() => code;
}

/// Habla con `web/invitacion.php`, que confirma el enlace y crea la cuenta.
class InviteLinkService {
  final String link;

  const InviteLinkService(this.link);

  Future<InviteLinkInfo> info() async {
    final data = await _post('info');
    final role = data['role']?.toString() ?? '';
    return InviteLinkInfo(
      email: data['email'].toString(),
      inviteIds: [for (final id in data['invites'] as List) id.toString()],
      place: (data['places'] as List).join(', '),
      role: role.isEmpty ? null : AppUser.parseUserRole(role),
      hasAccount: data['hasAccount'] == true,
    );
  }

  /// Crea la cuenta, con el correo ya confirmado.
  Future<void> createAccount(String name, String password) =>
      _post('accept', {'name': name, 'password': password});

  Future<void> resend() => _post('resend');

  Future<Map<String, dynamic>> _post(String action,
      [Map<String, String> extra = const {}]) async {
    final response = await http
        .post(
          Uri.parse('${appUrl}invitacion.php'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'action': action, 'invite': link, ...extra}),
        )
        .timeout(const Duration(seconds: 25));
    Object? data;
    try {
      data = jsonDecode(response.body);
    } on FormatException {
      data = null;
    }
    if (data is! Map<String, dynamic>) {
      throw const InviteLinkException('server');
    }
    if (response.statusCode != 200) {
      throw InviteLinkException(data['result']?.toString() ?? 'server');
    }
    return data;
  }
}
