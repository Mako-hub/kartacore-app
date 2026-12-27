import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Guarda en este equipo el conteo web a medio cargar, para que recargar la
/// página no lo borre. Hay uno solo, con su dueño (local y usuario).
class StockCountStore {
  static const _key = 'stock_count_draft';

  /// Uno más viejo ya no refleja lo que hay en el depósito.
  static const _maxAge = Duration(hours: 24);

  const StockCountStore();

  Future<void> save(String owner, Map<String, String> draft) {
    if (draft.isEmpty) return clear();
    final data = jsonEncode({
      'owner': owner,
      'savedAt': DateTime.now().millisecondsSinceEpoch,
      'draft': draft,
    });
    return _guard((prefs) => prefs.setString(_key, data));
  }

  Future<void> clear() => _guard((prefs) => prefs.remove(_key));

  /// El conteo de [owner]; vacío si no hay, es de otro o es viejo.
  Future<Map<String, String>> load(String owner) async {
    try {
      final text = (await SharedPreferences.getInstance()).getString(_key);
      if (text == null) return const {};
      final data = jsonDecode(text) as Map<String, dynamic>;
      final savedAt =
          DateTime.fromMillisecondsSinceEpoch(data['savedAt'] as int);
      if (data['owner'] != owner ||
          DateTime.now().difference(savedAt) > _maxAge) {
        return const {};
      }
      return Map<String, String>.from(data['draft'] as Map);
    } catch (e) {
      debugPrint('Non-critical: stock count not restored: $e');
      return const {};
    }
  }

  /// Sin poder guardar en el equipo, el conteo sigue en memoria.
  Future<void> _guard(
      Future<Object?> Function(SharedPreferences prefs) task) async {
    try {
      await task(await SharedPreferences.getInstance());
    } catch (e) {
      debugPrint('Non-critical: stock count not kept: $e');
    }
  }
}
