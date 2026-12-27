<?php
declare(strict_types=1);

const NEWS_MAX_BYTES = 3000000;
const NEWS_ITEMS_PER_SOURCE = 20;
const NEWS_MAX_REDIRECTS = 3;
const NEWS_MESSAGE_EVERY = 3;
const NEWS_FALLBACK_LANG = 'en';

// Lector de noticias del pizarrón, el mismo de makotech.ch.
// Todo va fuera de la carpeta pública, como la llave de Google:
// {carpeta que contiene a public_html}/mi_despensa_privado/
//   fuentes.txt           lo que se edita a mano
//   noticias_estado.txt   qué fuentes anduvieron la última vez
function news_dir(): string {
    $public = strpos(__DIR__ . '/', '/public_html/');
    return ($public === false ? dirname(__DIR__) : substr(__DIR__, 0, $public)) . '/mi_despensa_privado';
}

/** Parses fuentes.txt; wrong lines are skipped and reported in noticias_estado.txt. */
function news_config(): array {
    $lines = file(news_dir() . '/fuentes.txt', FILE_IGNORE_NEW_LINES);
    if ($lines === false) throw new RuntimeException('No se puede leer fuentes.txt');
    $cfg = ['enabled' => true, 'count' => 12, 'minutes' => 30, 'days' => 0, 'weights' => [], 'blocked' => [], 'messages' => [], 'sources' => [], 'warnings' => []];
    $lang = ''; // lo anotado antes del primer "idioma =" sale en todos
    foreach ($lines as $n => $raw) {
        $line = trim((string)preg_replace('/^\xEF\xBB\xBF|(^|\s)#.*$/', '', $raw));
        if ($line === '') continue;
        $cols = array_map('trim', explode('|', $line));
        if (count($cols) >= 2) {
            $kind = mb_strtolower($cols[0]);
            $url = $cols[2] ?? '';
            // "makotech.ch" is accepted as "https://makotech.ch"
            if (preg_match('#^[a-z0-9-]+(\.[a-z0-9-]+)+(/\S*)?$#i', $url)) $url = 'https://' . $url;
            $https = preg_match('#^https://#i', $url) && filter_var($url, FILTER_VALIDATE_URL);
            if ($kind === 'mensaje' && $cols[1] !== '') {
                $cfg['messages'][] = ['text' => news_text($cols[1]), 'url' => $https ? $url : '', 'lang' => $lang];
                if ($url !== '' && !$https) $cfg['warnings'][] = 'Línea ' . ($n + 1) . ': el enlace no es válido, el mensaje sale sin enlace';
            }
            elseif ($kind !== '' && $kind !== 'mensaje' && $cols[1] !== '' && $https) $cfg['sources'][sha1($lang . $url)] = ['id' => sha1($lang . $url), 'lang' => $lang, 'category' => $kind, 'name' => news_text($cols[1], 40), 'url' => $url];
            else $cfg['warnings'][] = 'Línea ' . ($n + 1) . ' ignorada: ' . $line;
            continue;
        }
        [$key, $value] = array_map('trim', explode('=', $line, 2) + [1 => '']);
        $list = array_values(array_filter(array_map('trim', explode(',', $value)), 'strlen'));
        switch (mb_strtolower($key)) {
            case 'idioma': $lang = mb_strtolower($value); break;
            case 'activo': $cfg['enabled'] = in_array(mb_strtolower($value), ['si', 'sí', '1', 'yes'], true); break;
            case 'titulares': $cfg['count'] = max(1, min(30, (int)$value)); break;
            case 'minutos': $cfg['minutes'] = max(10, (int)$value); break;
            case 'dias': case 'días': $cfg['days'] = max(0, (int)$value); break;
            case 'bloquear': $cfg['blocked'] = $list; break;
            case 'mezcla':
                foreach ($list as $pair) { [$c, $w] = array_map('trim', explode(':', $pair, 2) + [1 => '0']); $cfg['weights'][mb_strtolower($c)] = max(0.0, (float)$w); }
                break;
            default: $cfg['warnings'][] = 'Línea ' . ($n + 1) . ' ignorada: ' . $line;
        }
    }
    foreach (array_unique(array_column($cfg['sources'], 'category')) as $c) {
        if (!isset($cfg['weights'][$c])) $cfg['warnings'][] = "La categoría \"$c\" no está en mezcla: no se muestra";
    }
    return $cfg;
}
/** Solo las fuentes y los mensajes de $lang; si no tiene fuentes, las de inglés. */
function news_for_language(array $cfg, string $lang): array {
    $pick = fn(string $key, string $l) => array_filter($cfg[$key], fn($x) => $x['lang'] === '' || $x['lang'] === $l);
    $sources = $pick('sources', $lang) ?: $pick('sources', NEWS_FALLBACK_LANG);
    return ['sources' => $sources, 'messages' => array_values($pick('messages', $lang))] + $cfg;
}
function news_write(string $name, string $content): void {
    $tmp = news_dir() . '/' . $name . '.' . bin2hex(random_bytes(4));
    if (file_put_contents($tmp, $content) === false || !rename($tmp, news_dir() . '/' . $name)) throw new RuntimeException("No se pudo guardar $name");
}
function news_cache(): array {
    $file = news_dir() . '/noticias_cache.json';
    $data = is_file($file) ? json_decode((string)file_get_contents($file), true) : null;
    return is_array($data) ? $data : ['updated' => 0, 'config' => '', 'sources' => []];
}
function news_config_version(): string { return (string)md5_file(news_dir() . '/fuentes.txt'); }
/** Stale when the interval has passed or the sources file was edited. */
function news_is_stale(array $cfg, array $cache): bool {
    return time() - $cache['updated'] > $cfg['minutes'] * 60 || $cache['config'] !== news_config_version();
}

/** Returns [host, publicIp] or throws: https only, no private or reserved networks. */
function news_check_url(string $url): array {
    $p = parse_url($url);
    if (!$p || strtolower($p['scheme'] ?? '') !== 'https' || empty($p['host']) || isset($p['user']) || ($p['port'] ?? 443) !== 443) {
        throw new RuntimeException('La dirección tiene que empezar con https:// y usar el puerto normal');
    }
    $ips = filter_var(trim($p['host'], '[]'), FILTER_VALIDATE_IP) ? [trim($p['host'], '[]')] : (gethostbynamel($p['host']) ?: []);
    if (!$ips) throw new RuntimeException('No se encontró ese sitio');
    foreach ($ips as $ip) {
        if (!filter_var($ip, FILTER_VALIDATE_IP, FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE)) throw new RuntimeException('Dirección no permitida');
    }
    return [$p['host'], $ips[0]];
}
function news_fetch(string $url): string {
    for ($i = 0; $i <= NEWS_MAX_REDIRECTS; $i++) {
        [$host, $ip] = news_check_url($url);
        $body = '';
        $ch = curl_init($url);
        curl_setopt_array($ch, [
            CURLOPT_RESOLVE => ["$host:443:$ip"], CURLOPT_PROTOCOLS => CURLPROTO_HTTPS, CURLOPT_FOLLOWLOCATION => false,
            CURLOPT_CONNECTTIMEOUT => 4, CURLOPT_TIMEOUT => 8, CURLOPT_ENCODING => '', CURLOPT_USERAGENT => 'Mozilla/5.0 (compatible; RSS reader)',
            CURLOPT_WRITEFUNCTION => function ($c, $chunk) use (&$body) {
                $body .= $chunk;
                return strlen($body) > NEWS_MAX_BYTES ? 0 : strlen($chunk);
            }]);
        $ok = curl_exec($ch);
        $code = curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        $next = curl_getinfo($ch, CURLINFO_REDIRECT_URL);
        $error = curl_error($ch);
        if ($ok && $code >= 300 && $code < 400 && $next) { $url = $next; continue; }
        if (!$ok) throw new RuntimeException('No se pudo leer: ' . (strlen($body) > NEWS_MAX_BYTES ? 'archivo demasiado grande' : $error));
        if ($code !== 200) throw new RuntimeException("El sitio respondió con error $code");
        return $body;
    }
    throw new RuntimeException('Demasiadas redirecciones');
}
function news_text(string $raw, int $max = 160): string {
    $t = html_entity_decode(strip_tags($raw), ENT_QUOTES | ENT_HTML5, 'UTF-8');
    $t = trim((string)preg_replace('/[\s\p{C}]+/u', ' ', $t));
    return mb_strlen($t) > $max ? rtrim(mb_substr($t, 0, $max - 1)) . '…' : $t;
}
function news_parse(string $xml): array {
    if (stripos($xml, '<!ENTITY') !== false) throw new RuntimeException('El archivo no es un RSS seguro');
    $prev = libxml_use_internal_errors(true);
    $doc = new DOMDocument();
    $ok = $doc->loadXML(trim($xml), LIBXML_NONET);
    libxml_clear_errors(); libxml_use_internal_errors($prev);
    if (!$ok) throw new RuntimeException('Esa dirección no devuelve un RSS válido');
    $xp = new DOMXPath($doc);
    $items = [];
    foreach ($xp->query('//*[local-name()="item" or local-name()="entry"]') as $node) {
        $get = fn(string $q) => trim((string)$xp->evaluate("string($q)", $node));
        $title = news_text($get('*[local-name()="title"]'));
        $link = $get('*[local-name()="link"][not(@rel) or @rel="alternate"]/@href') ?: $get('*[local-name()="link"]');
        $link = (string)preg_replace('#^http://#i', 'https://', $link);
        if ($title === '' || !preg_match('#^https://#i', $link) || !filter_var($link, FILTER_VALIDATE_URL)) continue;
        $date = strtotime($get('*[local-name()="pubDate" or local-name()="published" or local-name()="updated" or local-name()="date"]')) ?: 0;
        $items[] = ['title' => $title, 'url' => $link, 'time' => $date];
    }
    if (!$items) throw new RuntimeException('El RSS no tiene titulares');
    usort($items, fn($a, $b) => $b['time'] <=> $a['time']);
    return array_slice($items, 0, NEWS_ITEMS_PER_SOURCE);
}
/** Refreshes all sources; a failing one keeps its last good headlines. */
function news_refresh(array $cfg): void {
    $lock = fopen(news_dir() . '/noticias.lock', 'c');
    if (!$lock || !flock($lock, LOCK_EX | LOCK_NB)) return;
    $cache = news_cache();
    if (!news_is_stale($cfg, $cache)) return;
    $version = news_config_version();
    $fresh = [];
    $report = ['Última actualización: ' . gmdate('Y-m-d H:i') . ' UTC', ''];
    foreach ($cfg['sources'] as $id => $src) {
        try {
            $fresh[$id] = news_parse(news_fetch($src['url']));
            $report[] = "OK     {$src['lang']} {$src['name']}: " . count($fresh[$id]) . ' titulares';
        } catch (Throwable $e) {
            $fresh[$id] = $cache['sources'][$id] ?? [];
            $report[] = "ERROR  {$src['lang']} {$src['name']}: " . $e->getMessage();
        }
    }
    news_write('noticias_cache.json', json_encode(['updated' => time(), 'config' => $version, 'sources' => $fresh], JSON_THROW_ON_ERROR | JSON_UNESCAPED_UNICODE | JSON_INVALID_UTF8_SUBSTITUTE));
    news_write('noticias_estado.txt', implode("\n", array_merge($report, $cfg['warnings'] ? ['', 'AVISOS'] : [], $cfg['warnings'])) . "\n");
}
/** Own messages open the ticker and come back, one at a time, every few headlines. */
function news_mix_messages(array $messages, array $headlines): array {
    if (!$messages) return $headlines;
    $out = $messages;
    foreach (array_chunk($headlines, NEWS_MESSAGE_EVERY) as $i => $chunk) {
        if ($i > 0) $out[] = $messages[($i - 1) % count($messages)];
        array_push($out, ...$chunk);
    }
    return $out;
}
/** Within the last $days (0 = no limit). Undated headlines pass; future dates are event ads, not news. */
function news_is_recent(int $time, int $days): bool {
    if ($days === 0 || $time === 0) return true;
    return $time >= time() - $days * 86400 && $time <= time() + 86400;
}
/** Allowed headlines per category, interleaved by source (newest first within each source). */
function news_pool(array $cfg, array $cache): array {
    $pool = [];
    foreach ($cfg['sources'] as $src) {
        $rank = 0;
        foreach ($cache['sources'][$src['id']] ?? [] as $it) {
            if (!news_is_recent($it['time'], $cfg['days'])) continue;
            foreach ($cfg['blocked'] as $word) if (mb_stripos($it['title'], $word) !== false) continue 2;
            $pool[$src['category']][] = $it + ['source' => $src['name'], 'rank' => $rank++ + mt_rand() / mt_getrandmax()];
        }
    }
    foreach ($pool as &$list) usort($list, fn($a, $b) => $a['rank'] <=> $b['rank']);
    return $pool;
}
/** Each slot draws its category by weight, so 98/1/1 holds over many visits. */
function news_select(array $cfg, array $cache): array {
    $pool = news_pool($cfg, $cache);
    $out = [];
    while (count($out) < $cfg['count']) {
        $weights = array_filter(array_intersect_key($cfg['weights'], array_filter($pool)));
        $total = array_sum($weights);
        if ($total <= 0) break;
        $r = mt_rand() / mt_getrandmax() * $total;
        $cat = array_key_last($weights);
        foreach ($weights as $c => $w) { if (($r -= $w) <= 0) { $cat = $c; break; } }
        $it = array_shift($pool[$cat]);
        $out[] = ['title' => $it['title'], 'url' => $it['url'], 'source' => $it['source'], 'category' => $cat];
    }
    return $out;
}
