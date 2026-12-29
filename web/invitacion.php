<?php
// Lo que abre el botón del correo de invitación. Quien tiene el enlace leyó ese
// correo, así que la cuenta nace con el correo confirmado.
declare(strict_types=1);
require __DIR__ . '/invitacion_comun.php';

const ACCOUNTS_URL = 'https://identitytoolkit.googleapis.com/v1/projects/' . PROJECT . '/accounts';
const TOKEN_URL = 'https://oauth2.googleapis.com/token';

function post(string $url, string $body, array $headers): array
{
    $request = curl_init($url);
    curl_setopt_array($request, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT => 10,
        CURLOPT_POSTFIELDS => $body,
        CURLOPT_HTTPHEADER => $headers,
    ]);
    $answer = json_decode((string) curl_exec($request), true);
    $status = curl_getinfo($request, CURLINFO_HTTP_CODE);
    if ($status !== 200 || !is_array($answer)) {
        $detail = $answer['error']['message'] ?? $answer['error'] ?? '';
        error_log("KartaCore invitacion: $status " . (is_string($detail) ? $detail : ''));
        finish(502, 'google');
    }
    return $answer;
}

function googlePass(array $key): string
{
    $now = time();
    $data = encode64(json_encode(['alg' => 'RS256', 'typ' => 'JWT'])) . '.' . encode64(json_encode([
        'iss' => $key['client_email'],
        'scope' => 'https://www.googleapis.com/auth/identitytoolkit',
        'aud' => 'https://oauth2.googleapis.com/token',
        'iat' => $now,
        'exp' => $now + 600,
    ]));
    if (!openssl_sign($data, $signature, $key['private_key'], OPENSSL_ALGO_SHA256)) {
        finish(503, 'key');
    }
    $answer = post(TOKEN_URL, http_build_query([
        'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
        'assertion' => $data . '.' . encode64($signature),
    ]), ['Content-Type: application/x-www-form-urlencoded']);
    return (string) ($answer['access_token'] ?? '');
}

$input = readInput();
$key = serviceKey();
if ($key === null) {
    finish(503, 'key');
}
$invite = openLink($input['invite'] ?? null, $key);
if ($invite === null) {
    finish(403, 'link');
}
$action = $input['action'] ?? '';

if ($action === 'resend') {
    if (!allowSend($invite['u'], $invite['e'] . '|' . implode('|', $invite['i']))) {
        finish(429, 'limit');
    }
    unset($invite['x']);
    $sent = sendInvite($invite);
    finish($sent ? 200 : 502, $sent ? 'sent' : 'mail');
}
if ($invite['x'] < time()) {
    finish(410, 'expired');
}

$pass = googlePass($key);
$call = fn(string $path, array $body) => post(
    ACCOUNTS_URL . $path,
    json_encode($body),
    ['Content-Type: application/json', 'Authorization: Bearer ' . $pass]
);
$account = $call(':lookup', ['email' => [$invite['e']]])['users'][0] ?? null;
// Una cuenta sin confirmar pudo abrirla otra persona con este correo: la
// contraseña la elige quien tiene el enlace.
$ready = $account !== null && ($account['emailVerified'] ?? false);

if ($action === 'info') {
    finish(200, 'ok', [
        'email' => $invite['e'],
        'invites' => $invite['i'],
        'places' => $invite['p'],
        'role' => $invite['r'],
        'hasAccount' => $ready,
    ]);
}
if ($action !== 'accept') {
    finish(400, 'input');
}
// Un enlace viejo no cambia la contraseña de una cuenta que ya funciona.
if ($ready) {
    finish(409, 'account');
}
$name = is_string($input['name'] ?? null) ? mb_substr(trim($input['name']), 0, 100) : '';
$password = $input['password'] ?? null;
if ($name === '' || !is_string($password) || mb_strlen($password) < 6 || strlen($password) > 1000) {
    finish(400, 'input');
}
$data = ['password' => $password, 'displayName' => $name, 'emailVerified' => true];
if ($account === null) {
    $call('', ['email' => $invite['e']] + $data);
} else {
    // `validSince` cierra las sesiones que hubiera abiertas.
    $call(':update', ['localId' => $account['localId'], 'validSince' => (string) time()] + $data);
}
finish(200, 'ok');
