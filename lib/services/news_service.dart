import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mi_despensa_app/services/invite_mailer.dart' show appUrl;
import 'package:mi_despensa_app/utils/board.dart';

/// Noticias del pizarrón: `web/noticias.php` las lee de las fuentes anotadas en
/// el servidor, que son otras para cada idioma. null si no se pudo: queda lo que
/// había.
Future<List<BoardLine>?> fetchNews(String languageCode) async {
  try {
    final response = await http
        .get(Uri.parse('${appUrl}noticias.php?idioma=$languageCode'))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 200) {
      return parseNews(utf8.decode(response.bodyBytes));
    }
    debugPrint('Non-critical: news not loaded: ${response.statusCode}');
  } catch (e) {
    debugPrint('Non-critical: news not loaded: $e');
  }
  return null;
}

/// Solo pasan los enlaces https: vienen de sitios ajenos.
@visibleForTesting
List<BoardLine> parseNews(String body) {
  final data = jsonDecode(body);
  final items = data is Map ? data['items'] : null;
  return [
    if (items is List)
      for (final item in items)
        if (item is Map)
          if (item['title'] case final String title when title.isNotEmpty)
            BoardLine(
              title,
              tone: BoardTone.news,
              who: switch (item['source']) {
                final String source when source.isNotEmpty => source,
                _ => null,
              },
              url: switch (item['url']) {
                final String url when Uri.tryParse(url)?.scheme == 'https' =>
                  url,
                _ => null,
              },
            ),
  ];
}
