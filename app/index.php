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
$serverTime = date('Y-m-d H:i:s T');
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

  if ($nameLen < NAME_MIN_LEN || $nameLen > NAME_MAX_LEN) {
    $errors[] = sprintf(
      'Nama wajib diisi (%d-%d karakter).',
      NAME_MIN_LEN,
      NAME_MAX_LEN
    );
  }
  if ($messageLen < MESSAGE_MIN_LEN || $messageLen > MESSAGE_MAX_LEN) {
    $errors[] = sprintf(
      'Pesan wajib diisi (%d-%d karakter).',
      MESSAGE_MIN_LEN,
      MESSAGE_MAX_LEN
    );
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
?>
<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>Tangguh — Status &amp; Buku Tamu</title>
  <style>
    :root {
      color-scheme: light;
      font-family: system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    }
    body {
      margin: 0;
      padding: 1.5rem;
      background: #f5f7fa;
      color: #1f2937;
      line-height: 1.5;
    }
    main {
      max-width: 760px;
      margin: 0 auto;
    }
    h1 {
      margin: 0 0 1rem;
      font-size: 1.6rem;
    }
    h2 {
      margin: 0 0 0.75rem;
      font-size: 1.15rem;
    }
    .card {
      background: #ffffff;
      border: 1px solid #d1d5db;
      border-radius: 8px;
      padding: 1rem 1.25rem;
      margin-bottom: 1rem;
    }
    .meta {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(160px, 1fr));
      gap: 0.75rem;
      margin: 0;
    }
    .meta dt {
      font-size: 0.8rem;
      color: #6b7280;
      text-transform: uppercase;
    }
    .meta dd {
      margin: 0.15rem 0 0;
      font-weight: 600;
      word-break: break-word;
    }
    .alert {
      padding: 0.75rem 1rem;
      border-radius: 6px;
      margin-bottom: 0.75rem;
      background: #fef2f2;
      border: 1px solid #fecaca;
      color: #991b1b;
    }
    .alert ul {
      margin: 0;
      padding-left: 1.25rem;
    }
    label {
      display: block;
      font-weight: 600;
      margin-bottom: 0.25rem;
    }
    input[type="text"],
    textarea {
      width: 100%;
      box-sizing: border-box;
      padding: 0.5rem 0.65rem;
      border: 1px solid #9ca3af;
      border-radius: 6px;
      font: inherit;
      margin-bottom: 0.75rem;
    }
    button {
      background: #1d4ed8;
      color: #ffffff;
      border: 0;
      border-radius: 6px;
      padding: 0.55rem 1rem;
      font: inherit;
      font-weight: 600;
      cursor: pointer;
    }
    button:hover {
      background: #1e40af;
    }
    .entry {
      border-top: 1px solid #e5e7eb;
      padding: 0.75rem 0;
    }
    .entry:first-of-type {
      border-top: 0;
      padding-top: 0;
    }
    .entry-head {
      font-size: 0.875rem;
      color: #4b5563;
      margin-bottom: 0.25rem;
    }
    .entry-head strong {
      color: #111827;
    }
    .entry-msg {
      margin: 0;
      white-space: pre-wrap;
      word-break: break-word;
    }
    .empty {
      color: #6b7280;
      margin: 0;
    }
  </style>
</head>
<body>
  <main>
    <h1>Tangguh — Platform Web Hosting</h1>

    <section class="card" aria-label="Status Backend">
      <h2>Status Backend</h2>
      <dl class="meta">
        <div>
          <dt>Nama Backend</dt>
          <dd><?= h($backendName) ?></dd>
        </div>
        <div>
          <dt>Hostname Container</dt>
          <dd><?= h($hostname) ?></dd>
        </div>
        <div>
          <dt>Waktu Server</dt>
          <dd><?= h($serverTime) ?></dd>
        </div>
        <div>
          <dt>Versi Konten</dt>
          <dd><?= h($contentVersion) ?></dd>
        </div>
      </dl>
    </section>

    <section class="card" aria-label="Buku Tamu">
      <h2>Buku Tamu</h2>

      <?php if (!$dbAvailable): ?>
        <div class="alert" role="status">Buku tamu sedang tidak tersedia</div>
      <?php else: ?>
        <?php if ($errors !== []): ?>
          <div class="alert" role="alert">
            <ul>
              <?php foreach ($errors as $error): ?>
                <li><?= h($error) ?></li>
              <?php endforeach; ?>
            </ul>
          </div>
        <?php endif; ?>

        <form method="post" action="/" novalidate>
          <label for="name">Nama (maks. <?= NAME_MAX_LEN ?> karakter)</label>
          <input id="name" name="name" type="text" value="<?= h($formName) ?>">

          <label for="message">Pesan (maks. <?= MESSAGE_MAX_LEN ?> karakter)</label>
          <textarea id="message" name="message" rows="3"><?= h($formMessage) ?></textarea>

          <button type="submit">Kirim Pesan</button>
        </form>

        <h3>10 Entri Terbaru</h3>
        <?php if ($entries === []): ?>
          <p class="empty">Belum ada entri buku tamu.</p>
        <?php else: ?>
          <?php foreach ($entries as $entry): ?>
            <article class="entry">
              <div class="entry-head">
                <strong><?= h((string) $entry['name']) ?></strong>
                &middot; lewat <?= h((string) $entry['backend']) ?>
                &middot; <?= h((string) $entry['created_at']) ?>
              </div>
              <p class="entry-msg"><?= h((string) $entry['message']) ?></p>
            </article>
          <?php endforeach; ?>
        <?php endif; ?>
      <?php endif; ?>
    </section>
  </main>
</body>
</html>
