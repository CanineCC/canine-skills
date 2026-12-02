<?php

/*
 * Known vulnerabilities in the locked dependencies, with `composer audit`, failing on:
 *   - an advisory that is not ignored by id in composer.json `config.audit.ignore` (composer's own exit code; it also
 *     fails on an abandoned package unless `audit.abandoned` says otherwise);
 *   - an ignore that no longer matches any advisory. Composer passes that silently, so an ignore would outlive its
 *     reason; here it fails, and the list can only shrink;
 *   - an ignore without a reason (the list form `["GHSA-..."]`, or an empty reason);
 *   - a class-wide switch: `audit.ignore-severity`, or `audit.abandoned` set to "ignore".
 * Each exemption is one advisory id with its reason:
 *   "config": { "audit": { "ignore": { "GHSA-xxxx-xxxx-xxxx": "why, and the question for the owner" } } }
 * Run from the repository root: `composer check-advisories` with the script
 *   "scripts": { "check-advisories": "@php check-advisories.php" }
 * or `php check-advisories.php`. Extra arguments go to `composer audit` (for example --no-dev). Composer is the running
 * one (COMPOSER_BINARY, set by composer for its scripts), else `composer` on the PATH.
 */

declare(strict_types=1);

/** A JSON value as text: scalars as they are, anything else as empty. */
$text = static fn (mixed $value): string => is_scalar($value) ? (string) $value : '';

/** A JSON value as an array, or empty. @return array<mixed> */
$map = static fn (mixed $value): array => is_array($value) ? $value : [];

$config = json_decode((string) @file_get_contents('composer.json'), true);
if (!is_array($config)) {
    fwrite(STDERR, "no readable composer.json here: run this from the repository root\n");
    exit(2);
}
$audit = $map($map($config['config'] ?? null)['audit'] ?? null);
$problems = [];

if (array_key_exists('ignore-severity', $audit)) {
    $problems[] = 'audit.ignore-severity ignores every advisory of a severity: remove it and ignore each advisory by id with its reason';
}
if (($audit['abandoned'] ?? null) === 'ignore') {
    $problems[] = 'audit.abandoned is "ignore": remove it (an abandoned package gets no security fixes)';
}

/** @var array<string, string> $reasons the ignored ids and their reasons */
$reasons = [];
$ignore = $map($audit['ignore'] ?? null);
foreach ($ignore as $key => $value) {
    $id = array_is_list($ignore) ? $text($value) : (string) $key;
    $reason = array_is_list($ignore) ? '' : (is_array($value) ? $text($value['reason'] ?? null) : $text($value));
    if (trim($reason) === '') {
        $problems[] = "audit.ignore {$id} has no reason: write it as \"{$id}\": \"<why it is safe for now, and the question for the owner>\"";
    }
    $reasons[$id] = $reason;
}

$composer = getenv('COMPOSER_BINARY');
$command = is_string($composer) && $composer !== '' ? [PHP_BINARY, $composer] : ['composer'];
$extra = array_slice($map($_SERVER['argv'] ?? null), 1);
$command = [...$command, 'audit', '--locked', '--format=json', '--no-interaction', ...array_values(array_map($text, $extra))];
$process = proc_open($command, [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
if (!is_resource($process)) {
    fwrite(STDERR, "cannot run composer audit\n");
    exit(2);
}
$out = (string) stream_get_contents($pipes[1]);
$err = (string) stream_get_contents($pipes[2]);
$code = proc_close($process);
$result = json_decode($out, true);
if (!is_array($result)) {
    fwrite(STDERR, "composer audit gave no report (exit {$code}):\n{$err}{$out}\n");
    exit($code === 0 ? 2 : $code);
}

/** The advisories of a report section, which composer keys by package. @return list<array<mixed>> */
$advisoriesIn = static function (mixed $byPackage) use ($map): array {
    $all = [];
    foreach ($map($byPackage) as $list) {
        foreach ($map($list) as $advisory) {
            if (is_array($advisory)) {
                $all[] = $advisory;
            }
        }
    }
    return $all;
};

/** Every id an advisory is known by: its Packagist id, CVE, GHSA and other source ids. @return list<string> */
$idsOf = static function (array $advisory) use ($text, $map): array {
    $ids = [$text($advisory['advisoryId'] ?? null), $text($advisory['cve'] ?? null)];
    foreach ($map($advisory['sources'] ?? null) as $source) {
        $ids[] = $text($map($source)['remoteId'] ?? null);
    }
    if (preg_match('/GHSA(-[0-9a-z]{4}){3}/', $text($advisory['link'] ?? null), $m) === 1) {
        $ids[] = $m[0];
    }
    return array_values(array_unique(array_filter($ids, static fn (string $id): bool => $id !== '')));
};

foreach ($advisoriesIn($result['advisories'] ?? null) as $advisory) {
    echo 'ADVISORY ', $text($advisory['packageName'] ?? null), ' ', implode(' ', $idsOf($advisory)), ': ',
        $text($advisory['title'] ?? null), ' (', $text($advisory['link'] ?? null), ")\n";
}
foreach ($map($result['abandoned'] ?? null) as $package => $replacement) {
    echo 'ABANDONED ', $package, is_string($replacement) ? " (use {$replacement})" : '', "\n";
}
$matched = [];
foreach ($advisoriesIn($result['ignored-advisories'] ?? null) as $advisory) {
    foreach ($idsOf($advisory) as $id) {
        $matched[strtoupper($id)] = true;
    }
    echo 'ignored ', $text($advisory['packageName'] ?? null), ' ', $text($advisory['advisoryId'] ?? null), ': ',
        $text($advisory['ignoreReason'] ?? null), "\n";
}
foreach (array_keys($reasons) as $id) {
    if (!isset($matched[strtoupper($id)])) {
        $problems[] = "audit.ignore {$id} no longer matches any advisory: delete it so the list only shrinks";
    }
}

foreach ($problems as $problem) {
    fwrite(STDERR, "FAIL: {$problem}\n");
}
if ($code !== 0) {
    fwrite(STDERR, "FAIL: composer audit found an advisory or abandoned package that is not ignored (listed above): upgrade, or ignore that one advisory by id with its reason\n");
}
exit($code !== 0 ? $code : ($problems === [] ? 0 : 1));
