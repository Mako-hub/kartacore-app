<?php
// Manda por correo una invitación que ya existe en la base. Solo quien la creó
// puede pedirlo, y el texto es fijo: nadie puede usarlo para otro correo.
declare(strict_types=1);
require __DIR__ . '/invitacion_comun.php';

const MAX_INVITES = 30;

// La base revisa el pase de la persona y sus permisos.
function readInvite(string $id, string $token): ?array
{
    $request = curl_init('https://firestore.googleapis.com/v1/projects/' . PROJECT
        . '/databases/(default)/documents/invites/' . rawurlencode($id));
    curl_setopt_array($request, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT => 8,
        CURLOPT_HTTPHEADER => ['Authorization: Bearer ' . $token],
    ]);
    $body = curl_exec($request);
    if (curl_getinfo($request, CURLINFO_HTTP_CODE) !== 200) {
        return null;
    }
    $fields = json_decode((string) $body, true)['fields'] ?? [];
    return array_map(fn($value) => (string) ($value['stringValue'] ?? ''), $fields);
}

$input = readInput();
$token = $input['token'] ?? null;
$ids = $input['invites'] ?? null;
if (!is_string($token) || !preg_match('/^[\w-]+\.[\w-]+\.[\w-]+$/D', $token)
    || !is_array($ids) || !$ids || count($ids) > MAX_INVITES) {
    finish(400, 'input');
}

$places = [];
$email = null;
$roles = [];
$uid = null;
foreach ($ids as $id) {
    $invite = is_string($id) ? readInvite($id, $token) : null;
    if ($invite === null) {
        finish(403, 'invite');
    }
    // El pase ya es de fiar: la base lo aceptó.
    $claims = json_decode(decode64(explode('.', $token)[1]), true);
    $uid = $claims['user_id'] ?? $claims['sub'] ?? '';
    $email ??= $invite['email'] ?? '';
    if ($uid === '' || ($invite['invitedBy'] ?? '') !== $uid || ($invite['email'] ?? '') !== $email) {
        finish(403, 'invite');
    }
    $roles[] = $invite['role'] ?? '';
    $name = ($invite['venueName'] ?? '') ?: ($invite['companyName'] ?? '');
    $places[] = mb_substr(trim(preg_replace('/[\p{C}\s]+|:\/\/|www\./u', ' ', $name) ?? ''), 0, 80);
}
if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
    finish(400, 'email');
}
if (!allowSend($uid, $email . '|' . implode('|', $ids))) {
    finish(429, 'limit');
}
$sent = sendInvite([
    'e' => $email,
    'i' => $ids,
    'p' => array_values(array_filter($places)),
    // Con un rol distinto en cada local no se nombra ninguno.
    'r' => count(array_unique($roles)) === 1 ? $roles[0] : '',
    'l' => is_string($input['lang'] ?? null) && isset(TEXTS[$input['lang']]) ? $input['lang'] : 'es',
    'u' => $uid,
]);
finish($sent ? 200 : 502, $sent ? 'sent' : 'mail');
