<?php

declare(strict_types=1);

// Tangguh demo application: status panel and PostgreSQL guestbook.
// Contract reference: docs/contracts/service-contract.md (A.4, A.5)
// Operational limits: docs/architecture.md section 3.2.

const NAME_MIN_LEN = 1;
const NAME_MAX_LEN = 32;
const MESSAGE_MIN_LEN = 1;
const MESSAGE_MAX_LEN = 500;
const GUESTBOOK_LIMIT = 10;

function h(string $value): string
{
  return htmlspecialchars($value, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
}

function envOrDefault(string $key, string $default): string
{
  $value = getenv($key);
  if ($value === false || $value === '') {
    return $default;
  }
  return $value;
}

function utf8Length(string $value): int
{
  if ($value === '') {
    return 0;
  }
  if (function_exists('mb_strlen')) {
    return mb_strlen($value, 'UTF-8');
  }
  $count = preg_match_all('/./us', $value);
  return $count === false ? strlen($value) : $count;
}

/** Format a timestamp as "10 Des 2026, 13.25 UTC" (Indonesian month names, UTC). */
function formatTimestamp(string $raw, bool $withSeconds = false): string
{
  $months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  try {
    $dt = (new DateTimeImmutable($raw))->setTimezone(new DateTimeZone('UTC'));
  } catch (Throwable $e) {
    return $raw;
  }
  return sprintf(
    '%d %s %s, %s UTC',
    (int) $dt->format('j'),
    $months[(int) $dt->format('n') - 1],
    $dt->format('Y'),
    $dt->format($withSeconds ? 'H.i.s' : 'H.i')
  );
}

function isoTimestamp(string $raw): string
{
  try {
    return (new DateTimeImmutable($raw))->format(DATE_ATOM);
  } catch (Throwable $e) {
    return '';
  }
}

/** CSS class for the backend identity colour; unknown names stay neutral. */
function backendClass(string $name): string
{
  return match ($name) {
    'backend-1' => 'b1',
    'backend-2' => 'b2',
    default => 'bx',
  };
}

function readContentVersion(string $path): string
{
  if (!is_readable($path)) {
    return 'unknown';
  }
  $raw = file_get_contents($path);
  if ($raw === false) {
    return 'unknown';
  }
  $trimmed = trim($raw);
  return $trimmed !== '' ? $trimmed : 'unknown';
}

function connectDatabase(): PDO
{
  $host = envOrDefault('DB_HOST', 'db');
  $port = envOrDefault('DB_PORT', '5432');
  $name = envOrDefault('DB_NAME', 'tangguh');
  $user = envOrDefault('DB_USER', 'tangguh_app');
  $passFile = envOrDefault('DB_PASS_FILE', '/run/secrets/db_password');

  if (!is_readable($passFile)) {
    throw new RuntimeException('Database password file is not readable.');
  }
  $passwordRaw = file_get_contents($passFile);
  if ($passwordRaw === false) {
    throw new RuntimeException('Failed to read database password file.');
  }
  $password = rtrim($passwordRaw, "\r\n");

  $dsn = sprintf(
    'pgsql:host=%s;port=%s;dbname=%s;connect_timeout=2',
    $host,
    $port,
    $name
  );

  return new PDO($dsn, $user, $password, [
    PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION,
    PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC,
    PDO::ATTR_EMULATE_PREPARES => false,
  ]);
}

header('Content-Type: text/html; charset=UTF-8');

$backendName = envOrDefault('BACKEND_NAME', 'unknown');
$hostname = gethostname();
if ($hostname === false) {
  $hostname = 'unknown';
}
$now = gmdate(DATE_ATOM);
$serverTime = formatTimestamp($now, true);

// Link to the HAProxy statistics page on the same host the visitor used (IP or name).
$requestHost = preg_replace('/:\d+$/', '', (string) ($_SERVER['HTTP_HOST'] ?? ''));
$statsUrl = preg_match('/^[A-Za-z0-9.-]+$/', $requestHost) === 1
  ? 'http://' . $requestHost . ':8404/stats'
  : '';
$contentVersion = readContentVersion(__DIR__ . '/VERSION');

$errors = [];
$formName = '';
$formMessage = '';
$dbAvailable = true;
$entries = [];
$pdo = null;

$method = $_SERVER['REQUEST_METHOD'] ?? 'GET';

if ($method === 'POST') {
  $formName = trim((string) ($_POST['name'] ?? ''));
  $formMessage = trim((string) ($_POST['message'] ?? ''));

  $nameLen = utf8Length($formName);
  $messageLen = utf8Length($formMessage);

  if ($nameLen < NAME_MIN_LEN) {
    $errors['name'] = 'Nama wajib diisi.';
  } elseif ($nameLen > NAME_MAX_LEN) {
    $errors['name'] = sprintf('Nama terlalu panjang: %d karakter, maksimal %d.', $nameLen, NAME_MAX_LEN);
  }
  if ($messageLen < MESSAGE_MIN_LEN) {
    $errors['message'] = 'Pesan wajib diisi.';
  } elseif ($messageLen > MESSAGE_MAX_LEN) {
    $errors['message'] = sprintf('Pesan terlalu panjang: %d karakter, maksimal %d.', $messageLen, MESSAGE_MAX_LEN);
  }

  if ($errors !== []) {
    http_response_code(400);
  } else {
    try {
      $pdo = connectDatabase();
      $stmt = $pdo->prepare(
        'INSERT INTO guestbook (name, message, backend) VALUES (:name, :message, :backend)'
      );
      $stmt->execute([
        ':name' => $formName,
        ':message' => $formMessage,
        ':backend' => substr($backendName, 0, 32),
      ]);

      // PRG pattern: HTTP 303 See Other prevents duplicate submission on refresh (AC-5.2.1).
      header('Location: /', true, 303);
      exit;
    } catch (Throwable $e) {
      error_log('[tangguh] guestbook insert failed: ' . $e->getMessage());
      $dbAvailable = false;
    }
  }
}

if ($dbAvailable) {
  try {
    if ($pdo === null) {
      $pdo = connectDatabase();
    }
    $stmt = $pdo->prepare(
      'SELECT id, name, message, backend, created_at '
      . 'FROM guestbook '
      . 'ORDER BY created_at DESC, id DESC '
      . 'LIMIT :limit'
    );
    $stmt->bindValue(':limit', GUESTBOOK_LIMIT, PDO::PARAM_INT);
    $stmt->execute();
    $entries = $stmt->fetchAll();
  } catch (Throwable $e) {
    error_log('[tangguh] guestbook query failed: ' . $e->getMessage());
    $dbAvailable = false;
  }
}
$backendClass = backendClass($backendName);
$entryCount = count($entries);
?>
<!DOCTYPE html>
<html lang="id" data-backend="<?= h($backendName) ?>">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="color-scheme" content="light">
  <title>Tangguh · <?= h($backendName) ?></title>
  <style>
    :root {
      --ground: #edf2f1;
      --surface: #ffffff;
      --line: #d3dcda;
      --line-soft: #e3e9e7;
      --ink: #1b1c1e;
      --ink-2: #4f5156;
      --ink-3: #66686d;
      --accent: #0d5c52;
      --accent-hover: #094a42;
      --accent-tint: #e3efec;
      --b1: #1d5bb8;
      --b1-tint: #e6eefa;
      --b2: #9c4a05;
      --b2-tint: #faeee2;
      --bx: #4f5156;
      --bx-tint: #e6ebea;
      --ok: #16613a;
      --ok-tint: #e4f2e9;
      --err: #a3241b;
      --err-tint: #fcedeb;
      --err-line: #efc3be;
      --radius: 10px;
      --ease-out: cubic-bezier(0.23, 1, 0.32, 1);
      --font: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Noto Sans", sans-serif;
      --mono: ui-monospace, "SF Mono", "Cascadia Mono", "JetBrains Mono", Menlo, Consolas, monospace;
    }
    *, *::before, *::after { box-sizing: border-box; }
    html { background: var(--ground); }
    body {
      margin: 0;
      font-family: var(--font);
      font-size: 1rem;
      line-height: 1.55;
      color: var(--ink);
      -webkit-font-smoothing: antialiased;
      text-rendering: optimizeLegibility;
    }
    ::selection { background: var(--accent-tint); color: var(--ink); }
    a { color: var(--accent); text-underline-offset: 0.2em; text-decoration-thickness: 1px; }
    a:hover { color: var(--accent-hover); }
    :focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: 4px; }
    .wrap { max-width: 1060px; margin: 0 auto; padding: 0 1.25rem; }

    /* Shell */
    .shell { border-bottom: 1px solid var(--line); background: var(--surface); }
    .shell .wrap { display: flex; align-items: center; gap: 0.75rem; min-height: 56px; }
    .brand { display: flex; align-items: center; gap: 0.6rem; font-weight: 650; letter-spacing: -0.01em; }
    .brand svg { flex: none; }
    .scope { margin-left: auto; color: var(--ink-3); font-size: 0.875rem; font-family: var(--mono); }

    /* Status */
    .status { padding-block: 2.75rem 2rem; }
    .served { margin: 0; font-weight: 650; letter-spacing: -0.025em; line-height: 1.1; }
    .served-label { display: block; font-size: 1rem; font-weight: 500; letter-spacing: 0; color: var(--ink-2); margin-bottom: 0.35rem; }
    .served-name { display: inline-block; font-size: clamp(2.25rem, 6vw, 3.5rem); color: var(--b); }
    .b1 { --b: var(--b1); --bt: var(--b1-tint); }
    .b2 { --b: var(--b2); --bt: var(--b2-tint); }
    .bx { --b: var(--bx); --bt: var(--bx-tint); }
    .hint { margin: 0.75rem 0 0; color: var(--ink-2); max-width: 62ch; }
    .prev { margin: 0.25rem 0 0; color: var(--ink-3); font-size: 0.875rem; }
    .changed .served-name { animation: settle 240ms var(--ease-out) both; }
    @keyframes settle { from { opacity: 0.35; transform: translateY(6px); } to { opacity: 1; transform: none; } }

    .facts {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      margin: 2rem 0 0;
      background: var(--surface);
      border: 1px solid var(--line);
      border-radius: var(--radius);
    }
    .facts > div { padding: 0.9rem 1.1rem; min-width: 0; }
    .facts > div + div { border-left: 1px solid var(--line-soft); }
    .facts dt { font-size: 0.8125rem; color: var(--ink-3); }
    .facts dd { margin: 0.2rem 0 0; font-weight: 600; overflow-wrap: anywhere; font-variant-numeric: tabular-nums; }
    .mono { font-family: var(--mono); font-size: 0.9375rem; font-weight: 500; }
    .state { display: inline-flex; align-items: center; gap: 0.45rem; }
    .state::before { content: ""; width: 8px; height: 8px; border-radius: 50%; background: currentColor; }
    .state.up { color: var(--ok); }
    .state.down { color: var(--err); }

    /* Guestbook */
    .guestbook {
      display: grid;
      grid-template-columns: minmax(0, 360px) minmax(0, 1fr);
      gap: 2.5rem;
      padding-block: 1.75rem 3rem;
    }
    h2 { margin: 0 0 0.35rem; font-size: 1.25rem; letter-spacing: -0.015em; line-height: 1.25; }
    .lede { margin: 0 0 1.25rem; color: var(--ink-2); font-size: 0.9375rem; }
    .field { margin-bottom: 1rem; }
    .field-head { display: flex; justify-content: space-between; align-items: baseline; gap: 1rem; margin-bottom: 0.35rem; }
    label { font-weight: 600; font-size: 0.9375rem; }
    .count { font-size: 0.8125rem; color: var(--ink-3); font-variant-numeric: tabular-nums; }
    .count.over { color: var(--err); font-weight: 600; }
    input[type="text"], textarea {
      width: 100%;
      padding: 0.6rem 0.75rem;
      font: inherit;
      color: var(--ink);
      background: var(--surface);
      border: 1px solid #838f8d;
      border-radius: 8px;
      caret-color: var(--accent);
      transition: border-color 150ms ease, box-shadow 150ms ease;
    }
    textarea { resize: vertical; min-height: 6.5rem; }
    input[type="text"]:focus, textarea:focus { outline: none; border-color: var(--accent); box-shadow: 0 0 0 3px var(--accent-tint); }
    [aria-invalid="true"] { border-color: var(--err) !important; }
    [aria-invalid="true"]:focus { box-shadow: 0 0 0 3px var(--err-tint) !important; }
    .field-error { margin: 0.35rem 0 0; color: var(--err); font-size: 0.875rem; }
    button {
      font: inherit;
      font-weight: 600;
      color: #fff;
      background: var(--accent);
      border: 0;
      border-radius: 8px;
      padding: 0.65rem 1.2rem;
      cursor: pointer;
      transition: background-color 150ms ease, transform 120ms var(--ease-out);
    }
    button:active { transform: scale(0.97); }
    @media (hover: hover) and (pointer: fine) { button:hover { background: var(--accent-hover); } }

    .notice {
      padding: 1rem 1.1rem;
      border-radius: var(--radius);
      background: var(--err-tint);
      border: 1px solid var(--err-line);
      color: var(--err);
    }
    .notice strong { display: block; font-size: 1rem; }
    .notice p { margin: 0.25rem 0 0; color: #6e1c16; font-size: 0.9375rem; }

    .list-head { display: flex; justify-content: space-between; align-items: baseline; gap: 1rem; margin-bottom: 0.75rem; }
    .list-head h2 { margin: 0; }
    .list-head span { color: var(--ink-3); font-size: 0.875rem; }
    .entries { list-style: none; margin: 0; padding: 0; background: var(--surface); border: 1px solid var(--line); border-radius: var(--radius); }
    .entry { padding: 1rem 1.1rem; }
    .entry + .entry { border-top: 1px solid var(--line-soft); }
    .entry-top { display: flex; align-items: baseline; gap: 0.6rem; flex-wrap: wrap; }
    .entry-name { font-weight: 600; overflow-wrap: anywhere; }
    .entry-time { margin-left: auto; color: var(--ink-3); font-size: 0.8125rem; font-variant-numeric: tabular-nums; white-space: nowrap; }
    .entry-msg { margin: 0.3rem 0 0.55rem; white-space: pre-wrap; overflow-wrap: anywhere; max-width: 70ch; }
    .chip {
      display: inline-flex; align-items: center; gap: 0.4rem;
      padding: 0.1rem 0.55rem;
      font-size: 0.8125rem; font-weight: 600;
      color: var(--b); background: var(--bt);
      border-radius: 999px;
    }
    .chip::before { content: ""; width: 6px; height: 6px; border-radius: 50%; background: currentColor; }
    .empty { padding: 2rem 1.1rem; color: var(--ink-2); text-align: center; background: var(--surface); border: 1px dashed var(--line); border-radius: var(--radius); }
    .empty p { margin: 0; }

    hr.rule { margin: 0; border: 0; border-top: 1px solid var(--line); }
    .foot { border-top: 1px solid var(--line); color: var(--ink-3); font-size: 0.875rem; }
    .foot .wrap { display: flex; flex-wrap: wrap; gap: 0.5rem 1.5rem; padding-top: 1rem; padding-bottom: 1.5rem; }

    @media (max-width: 860px) {
      .guestbook { grid-template-columns: minmax(0, 1fr); gap: 2rem; }
      .facts { grid-template-columns: repeat(2, minmax(0, 1fr)); }
      .facts > div + div { border-left: 0; }
      .facts > div:nth-child(even) { border-left: 1px solid var(--line-soft); }
      .facts > div:nth-child(n + 3) { border-top: 1px solid var(--line-soft); }
      .status { padding-block-start: 2rem; }
    }
    @media (max-width: 480px) {
      .scope { display: none; }
      .entry-time { margin-left: 0; width: 100%; }
    }
    @media (prefers-reduced-motion: reduce) {
      .changed .served-name { animation-name: fade; }
      @keyframes fade { from { opacity: 0.35; } to { opacity: 1; } }
      button { transition: background-color 150ms ease; }
      button:active { transform: none; }
    }
  </style>
</head>
<body>
  <header class="shell">
    <div class="wrap">
      <div class="brand">
        <svg width="26" height="26" viewBox="0 0 26 26" aria-hidden="true">
          <rect x="1" y="1" width="24" height="24" rx="7" fill="var(--accent)"/>
          <path d="M7 8.5h12M13 8.5v10M8.5 18.5h3M14.5 18.5h3" stroke="#fff" stroke-width="2.2" stroke-linecap="round"/>
        </svg>
        <span>Tangguh</span>
      </div>
      <?php if ($requestHost !== ''): ?>
        <span class="scope"><?= h($requestHost) ?></span>
      <?php endif; ?>
    </div>
  </header>

  <main>
    <section class="status wrap" aria-labelledby="served">
      <h1 class="served <?= $backendClass ?>" id="served">
        <span class="served-label">Halaman ini dilayani oleh</span>
        <span class="served-name"><?= h($backendName) ?></span>
      </h1>
      <p class="hint">Setiap kali halaman dimuat ulang, HAProxy mengirim request ke backend berikutnya. Bila satu backend mati, semua request pindah ke backend yang masih sehat.</p>
      <p class="prev" id="prev" hidden></p>

      <dl class="facts">
        <div>
          <dt>Hostname container</dt>
          <dd class="mono"><?= h($hostname) ?></dd>
        </div>
        <div>
          <dt>Waktu server</dt>
          <dd><time datetime="<?= h($now) ?>"><?= h($serverTime) ?></time></dd>
        </div>
        <div>
          <dt>Versi konten (NFS)</dt>
          <dd class="mono"><?= h($contentVersion) ?></dd>
        </div>
        <div>
          <dt>Basis data</dt>
          <dd>
            <?php if ($dbAvailable): ?>
              <span class="state up">Tersambung</span>
            <?php else: ?>
              <span class="state down">Tidak tersambung</span>
            <?php endif; ?>
          </dd>
        </div>
      </dl>
    </section>

    <div class="wrap"><hr class="rule"></div>

    <section class="guestbook wrap" aria-label="Buku tamu">
      <div>
        <h2>Buku tamu</h2>
        <p class="lede">Pesan disimpan di PostgreSQL, jadi entri yang ditulis lewat satu backend juga terbaca dari backend lain.</p>

        <?php if (!$dbAvailable): ?>
          <div class="notice" role="status">
            <strong>Buku tamu sedang tidak tersedia</strong>
            <p>Basis data tidak bisa dihubungi. Bagian lain halaman ini tetap berjalan; coba lagi setelah basis data kembali.</p>
          </div>
        <?php else: ?>
          <form method="post" action="/" novalidate>
            <div class="field">
              <div class="field-head">
                <label for="name">Nama</label>
                <span class="count" data-count-for="name" data-max="<?= NAME_MAX_LEN ?>"><?= NAME_MIN_LEN ?>–<?= NAME_MAX_LEN ?> karakter</span>
              </div>
              <input id="name" name="name" type="text" autocomplete="name" value="<?= h($formName) ?>"
                <?= isset($errors['name']) ? 'aria-invalid="true" aria-describedby="name-error"' : '' ?>>
              <?php if (isset($errors['name'])): ?>
                <p class="field-error" id="name-error"><?= h($errors['name']) ?></p>
              <?php endif; ?>
            </div>

            <div class="field">
              <div class="field-head">
                <label for="message">Pesan</label>
                <span class="count" data-count-for="message" data-max="<?= MESSAGE_MAX_LEN ?>"><?= MESSAGE_MIN_LEN ?>–<?= MESSAGE_MAX_LEN ?> karakter</span>
              </div>
              <textarea id="message" name="message" rows="4"
                <?= isset($errors['message']) ? 'aria-invalid="true" aria-describedby="message-error"' : '' ?>><?= h($formMessage) ?></textarea>
              <?php if (isset($errors['message'])): ?>
                <p class="field-error" id="message-error"><?= h($errors['message']) ?></p>
              <?php endif; ?>
            </div>

            <button type="submit">Kirim pesan</button>
          </form>
        <?php endif; ?>
      </div>

      <?php if ($dbAvailable): ?>
        <div>
          <div class="list-head">
            <h2>Entri terbaru</h2>
            <span><?= $entryCount ?> dari maks. <?= GUESTBOOK_LIMIT ?> ditampilkan</span>
          </div>
          <?php if ($entries === []): ?>
            <div class="empty"><p>Belum ada entri buku tamu. Pesan pertama akan muncul di sini.</p></div>
          <?php else: ?>
            <ol class="entries">
              <?php foreach ($entries as $entry): ?>
                <?php $entryBackend = (string) $entry['backend']; $created = (string) $entry['created_at']; ?>
                <li class="entry">
                  <div class="entry-top">
                    <span class="entry-name"><?= h((string) $entry['name']) ?></span>
                    <time class="entry-time" datetime="<?= h(isoTimestamp($created)) ?>"><?= h(formatTimestamp($created)) ?></time>
                  </div>
                  <p class="entry-msg"><?= h((string) $entry['message']) ?></p>
                  <span class="chip <?= backendClass($entryBackend) ?>" title="Ditulis lewat <?= h($entryBackend) ?>"><?= h($entryBackend) ?></span>
                </li>
              <?php endforeach; ?>
            </ol>
          <?php endif; ?>
        </div>
      <?php endif; ?>
    </section>
  </main>

  <footer class="foot">
    <div class="wrap">
      <a href="/health">Health check (/health)</a>
      <?php if ($statsUrl !== ''): ?>
        <a href="<?= h($statsUrl) ?>">Statistik HAProxy</a>
      <?php endif; ?>
      <span>Tangguh · proyek Administrasi dan Manajemen Jaringan</span>
    </div>
  </footer>

  <script>
    (function () {
      var root = document.documentElement;
      var current = root.getAttribute('data-backend') || '';
      var previous = null;
      try {
        previous = sessionStorage.getItem('tangguh:backend');
        sessionStorage.setItem('tangguh:backend', current);
      } catch (e) { /* storage blocked: skip the hint */ }
      var note = document.getElementById('prev');
      if (previous && note) {
        note.textContent = previous === current
          ? 'Request sebelumnya juga dilayani ' + previous + '.'
          : 'Request sebelumnya dilayani ' + previous + '.';
        note.hidden = false;
        if (previous !== current) {
          document.getElementById('served').classList.add('changed');
        }
      }

      // Live character count; the server still validates (AC-5.2.2).
      var counters = document.querySelectorAll('[data-count-for]');
      Array.prototype.forEach.call(counters, function (counter) {
        var field = document.getElementById(counter.getAttribute('data-count-for'));
        var max = parseInt(counter.getAttribute('data-max'), 10);
        if (!field) { return; }
        var update = function () {
          var length = Array.from(field.value.trim()).length;
          counter.textContent = length + ' / ' + max;
          counter.classList.toggle('over', length > max);
        };
        field.addEventListener('input', update);
        if (field.value !== '') { update(); }
      });
    })();
  </script>
</body>
</html>
