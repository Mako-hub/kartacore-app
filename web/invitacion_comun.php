<?php
// Lo que comparten invitar.php (manda el correo) e invitacion.php (lo que abre
// el botón de ese correo). Abierto solo, no hace nada.
declare(strict_types=1);

const PROJECT = 'mi-despensa-app';
const SENDER = 'service@makotech.ch';
const APP_URL = 'https://kartacore.makotech.ch/';
const WAIT_SECONDS = 60;
const MAX_PER_USER_DAY = 40;
const MAX_PER_DAY = 200;
const LINK_DAYS = 7;

// Asunto, qué pasó, qué hacer con el enlace propio, qué hacer sin él, botón, pie.
const TEXTS = [
    'es' => ['Te invitaron a %s', 'Te invitaron a %s en KartaCore.', 'Toca el botón, elige tu contraseña y ya puedes entrar. El enlace vale 7 días y es solo para ti: no lo reenvíes.', 'Regístrate con %s y acepta la invitación. Si ya tienes cuenta, entra con ese correo.', 'Entrar a KartaCore', 'Si no esperabas este correo, puedes ignorarlo.'],
    'en' => ['You were invited to %s', 'You were invited to %s on KartaCore.', 'Press the button, choose your password and you can get started. The link is valid for 7 days and is only for you: please don’t forward it.', 'Sign up with %s and accept the invitation. If you already have an account, sign in with that email.', 'Open KartaCore', 'If you were not expecting this email, you can ignore it.'],
    'de' => ['Einladung zu %s', 'Du wurdest zu %s auf KartaCore eingeladen.', 'Klicke auf die Schaltfläche, wähle dein Passwort und es kann losgehen. Der Link ist 7 Tage gültig und nur für dich: Bitte leite ihn nicht weiter.', 'Registriere dich mit %s und nimm die Einladung an. Wenn du schon ein Konto hast, melde dich mit dieser Adresse an.', 'KartaCore öffnen', 'Falls du diese E-Mail nicht erwartet hast, kannst du sie ignorieren.'],
    'it' => ['Invito a %s', 'Hai ricevuto un invito a %s su KartaCore.', 'Premi il pulsante, scegli la tua password e puoi entrare. Il link vale 7 giorni ed è solo per te: non inoltrarlo.', 'Registrati con %s e accetta l’invito. Se hai già un account, accedi con quell’email.', 'Apri KartaCore', 'Se non aspettavi questa email, puoi ignorarla.'],
    'fr' => ['Invitation à %s', 'Vous avez été invité à %s sur KartaCore.', 'Appuyez sur le bouton, choisissez votre mot de passe et vous pourrez entrer. Le lien est valable 7 jours et vous est réservé : ne le transférez pas.', 'Inscrivez-vous avec %s et acceptez l’invitation. Si vous avez déjà un compte, connectez-vous avec cette adresse.', 'Ouvrir KartaCore', 'Si vous n’attendiez pas cet e-mail, vous pouvez l’ignorer.'],
];

function finish(int $status, string $result, array $extra = []): void
{
    http_response_code($status);
    header('Content-Type: application/json');
    header('Cache-Control: no-store');
    echo json_encode(['result' => $result] + $extra);
    exit;
}

function readInput(): array
{
    if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
        finish(405, 'method');
    }
    $input = json_decode((string) file_get_contents('php://input', false, null, 0, 20000), true);
    return is_array($input) ? $input : [];
}

// La llave de Google va fuera de la carpeta pública, para que nadie la baje:
// {carpeta que contiene a public_html}/mi_despensa_privado/llave.json
function serviceKey(): ?array
{
    $public = strpos(__DIR__ . '/', '/public_html/');
    $folder = $public === false ? dirname(__DIR__) : substr(__DIR__, 0, $public);
    $file = $folder . '/mi_despensa_privado/llave.json';
    $key = is_readable($file) ? json_decode((string) file_get_contents($file), true) : null;
    return is_string($key['private_key'] ?? null) && is_string($key['client_email'] ?? null) ? $key : null;
}

function encode64(string $data): string
{
    return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
}

function decode64(string $data): string
{
    return (string) base64_decode(strtr($data, '-_', '+/'));
}

function signLink(string $data, array $key): string
{
    return encode64(hash_hmac('sha256', $data, 'invitacion|' . $key['private_key'], true));
}

// El enlace lleva la invitación firmada: no se puede inventar ni cambiar.
function makeLink(array $invite, array $key): string
{
    $data = encode64(json_encode(['x' => time() + LINK_DAYS * 86400] + $invite, JSON_UNESCAPED_UNICODE));
    return APP_URL . '?invitacion=' . $data . '.' . signLink($data, $key);
}

function openLink(mixed $link, array $key): ?array
{
    $parts = is_string($link) ? explode('.', $link) : [];
    if (count($parts) !== 2 || !hash_equals(signLink($parts[0], $key), $parts[1])) {
        return null;
    }
    $invite = json_decode(decode64($parts[0]), true);
    return is_array($invite) ? $invite : null;
}

// Anota los envíos del día, para que nadie mande correos en masa.
function allowSend(string $uid, string $key): bool
{
    $file = fopen(sys_get_temp_dir() . '/mi_despensa_invites_' . md5(__DIR__) . '.json', 'c+');
    if ($file === false || !flock($file, LOCK_EX)) {
        return false;
    }
    $now = time();
    $sent = array_filter(
        json_decode((string) stream_get_contents($file), true) ?: [],
        fn($entry) => $entry[0] > $now - 86400
    );
    $byUser = array_filter($sent, fn($entry) => $entry[1] === $uid);
    $repeated = array_filter($byUser, fn($entry) => $entry[2] === $key && $entry[0] > $now - WAIT_SECONDS);
    $allowed = !$repeated && count($byUser) < MAX_PER_USER_DAY && count($sent) < MAX_PER_DAY;
    if ($allowed) {
        $sent[] = [$now, $uid, $key];
        ftruncate($file, 0);
        rewind($file);
        fwrite($file, json_encode(array_values($sent)));
    }
    fclose($file);
    return $allowed;
}

// $invite: e correo, i ids, p lugares, r rol, l idioma, u quién invitó.
function sendInvite(array $invite): bool
{
    [$subject, $intro, $steps, $plainSteps, $button, $ignore] = TEXTS[$invite['l']];
    $key = serviceKey();
    $link = $key ? makeLink($invite, $key) : APP_URL;
    $place = implode(', ', $invite['p']) ?: 'KartaCore';
    $intro = sprintf($intro, $place);
    $steps = $key ? $steps : sprintf($plainSteps, $invite['e']);
    $safe = fn(string $text) => htmlspecialchars($text, ENT_QUOTES, 'UTF-8');

    $plain = "$intro\n\n$steps\n\n$link\n\n$ignore\n";
    $html = '<!doctype html><html lang="' . $invite['l'] . '"><body style="margin:0;padding:24px;background:#F6F4EF;font-family:Arial,sans-serif;color:#26211b">'
        . '<div style="max-width:480px;margin:0 auto;background:#ffffff;border-radius:8px;padding:28px">'
        . '<p style="margin:0 0 20px;font-size:18px;color:#1B4332"><span style="font-weight:500">Karta</span><span style="font-weight:700;color:#D8882A">Core</span></p>'
        . '<p style="font-size:16px;line-height:1.5">' . $safe($intro) . '</p>'
        . '<p style="font-size:15px;line-height:1.5">' . $safe($steps) . '</p>'
        . '<p style="margin:26px 0"><a href="' . $safe($link) . '" style="display:inline-block;background:#9A4C08;color:#ffffff;text-decoration:none;padding:12px 20px;border-radius:6px;font-weight:bold">' . $safe($button) . '</a></p>'
        . '<p style="font-size:13px;color:#5a5147">' . $safe($ignore) . '</p></div></body></html>';

    $boundary = 'md' . bin2hex(random_bytes(12));
    $part = fn(string $type, string $text) => "--$boundary\r\nContent-Type: $type; charset=UTF-8\r\nContent-Transfer-Encoding: base64\r\n\r\n"
        . chunk_split(base64_encode($text));
    return mail(
        $invite['e'],
        mb_encode_mimeheader(sprintf($subject, $place), 'UTF-8', 'B', "\r\n"),
        $part('text/plain', $plain) . $part('text/html', $html) . "--$boundary--\r\n",
        [
            'From' => 'KartaCore <' . SENDER . '>',
            'Reply-To' => SENDER,
            'MIME-Version' => '1.0',
            'Content-Type' => "multipart/alternative; boundary=\"$boundary\"",
        ],
        '-f' . SENDER
    );
}
