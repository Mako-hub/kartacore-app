<?php
declare(strict_types=1);
require __DIR__ . '/noticias_comun.php';
header('Content-Type: application/json; charset=UTF-8');
header('X-Content-Type-Options: nosniff');
header('Cache-Control: no-store');
// Sin fuentes el pizarrón sale igual, solo sin noticias.
if (!is_readable(news_dir() . '/fuentes.txt')) exit('{"ok":true,"items":[]}');
try {
    $cfg = news_config();
    $cache = news_cache();
    $shown = news_for_language($cfg, is_string($_GET['idioma'] ?? null) ? $_GET['idioma'] : '');
    $messages = array_map(fn($m) => ['title' => $m['text'], 'url' => $m['url'], 'source' => '', 'category' => 'mensaje'], $shown['messages']);
    $body = json_encode(['ok' => true, 'items' => $cfg['enabled'] ? news_mix_messages($messages, news_select($shown, $cache)) : []],
        JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
} catch (Throwable $e) {
    error_log('noticias: ' . $e->getMessage());
    http_response_code(500);
    exit('{"ok":false,"items":[]}');
}
$stale = $cfg['enabled'] && news_is_stale($cfg, $cache);
if (!$stale) exit($body);

// Answer first, refresh afterwards: visitors never wait for the sources
ignore_user_abort(true);
set_time_limit(180);
if (function_exists('litespeed_finish_request')) { echo $body; litespeed_finish_request(); }
elseif (function_exists('fastcgi_finish_request')) { echo $body; fastcgi_finish_request(); }
else {
    header('Content-Length: ' . strlen($body));
    header('Connection: close');
    echo $body;
    while (ob_get_level() > 0) ob_end_flush();
    flush();
}
try { news_refresh($cfg); } catch (Throwable $e) { error_log('noticias: ' . $e->getMessage()); }
