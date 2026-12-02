<?php

declare(strict_types=1);

namespace Tests\Architecture;

use PHPUnit\Framework\Attributes\Test;
use PHPUnit\Framework\TestCase;

/**
 * Every accepted architecture decision names what enforces it, and what it names exists. Reads each ADR in ADR_FOLDER
 * and its status in any common form ("Status: Accepted", "**Status:** Accepted", "**Status**: Accepted", a "## Status"
 * heading with the value on the next line, a "| **Status** | Accepted |" table row, or "status:" in front matter); an
 * ADR whose status cannot be read fails. For an accepted one, takes the lines under its "## Enforced by", or, for an
 * adopted ADR kept in its own format, under "## <its file name>" in the register REGISTER, of the form
 * "- `kind`: `path` ...", and fails when there are none, a kind is unknown, a path does not exist ("path:line" and
 * "path#Name" are read as "path"), or a review-only line gives no reason. Proposed and superseded decisions are not
 * checked. README.md, template* and the register are not ADRs.
 * The root is ADR_REPOSITORY_ROOT when set, else the nearest folder above this file holding .git.
 * Copy this file into the existing test folder, set its namespace to that folder's, and set ADR_FOLDER.
 */
final class AdrsAreEnforcedTest extends TestCase
{
    /** The ADR folder, from the repository root. */
    private const ADR_FOLDER = 'docs/adr';

    /** The register for adopted ADRs whose text stays as it was: "## <file name>" then its lines. */
    private const REGISTER = 'enforced-by.md';

    private const KINDS = ['compile', 'analyzer', 'architecture-test', 'behaviour-test', 'review-only'];

    #[Test]
    public function every_accepted_decision_names_an_enforcement_that_exists(): void
    {
        $root = self::repositoryRoot();
        $folder = $root . '/' . self::ADR_FOLDER;
        self::assertDirectoryExists($folder, 'no ADR folder at ' . self::ADR_FOLDER . ': set ADR_FOLDER at the top of this test');

        $problems = [];
        $registerPath = $folder . '/' . self::REGISTER;
        $register = is_file($registerPath) ? (string) file_get_contents($registerPath) : '';
        $adrs = glob($folder . '/*.md');
        $adrs = $adrs === false ? [] : $adrs;
        sort($adrs, SORT_STRING);
        foreach ($adrs as $adr) {
            $name = basename($adr);
            if ($name === self::REGISTER || strcasecmp($name, 'README.md') === 0 || stripos($name, 'template') === 0) {
                continue;
            }
            $text = (string) file_get_contents($adr);
            $status = self::statusOf($text);
            if ($status === null) {
                $problems[] = "{$name}: its status cannot be read (write 'Status: Accepted', or Proposed, Superseded)";
                continue;
            }
            if (!str_starts_with($status, 'accepted')) {
                continue;
            }

            $lines = self::section($text, 'Enforced by');
            if ($lines === []) {
                $lines = self::section($register, preg_quote($name, '/'));
            }
            if ($lines === []) {
                $problems[] = "{$name}: accepted, but no line under '## Enforced by'";
                continue;
            }
            foreach ($lines as $line) {
                if (preg_match('/^- `(?<kind>[a-z-]+)`:\s*(?<rest>.*)$/', $line, $m) !== 1) {
                    $problems[] = "{$name}: '{$line}' is not '- `kind`: `path` ...'";
                    continue;
                }
                $kind = $m['kind'];
                $rest = trim($m['rest']);
                if (!in_array($kind, self::KINDS, true)) {
                    $problems[] = "{$name}: unknown kind '{$kind}' (one of " . implode(', ', self::KINDS) . ')';
                    continue;
                }
                if ($kind === 'review-only') {
                    if (strlen($rest) < 20 || stripos($rest, 'not yet enforced') !== false) {
                        $problems[] = "{$name}: review-only needs the reason no check can decide it and what a reviewer looks for";
                    }
                    continue;
                }
                if (preg_match('/^`(?<path>[^`]+)`/', $rest, $p) !== 1) {
                    $problems[] = "{$name}: '{$kind}' names no file or setting in backticks";
                    continue;
                }
                $file = (string) preg_replace('/[:#].*$/', '', $p['path']);
                if (!file_exists($root . '/' . $file)) {
                    $problems[] = "{$name}: '{$kind}' names {$file}, which does not exist";
                }
            }
        }

        self::assertTrue($problems === [], "Decisions without a working enforcement:\n" . implode("\n", $problems));
    }

    /**
     * The "- " lines under the level-2 heading whose text matches $heading (a regex).
     *
     * @return list<string>
     */
    private static function section(string $text, string $heading): array
    {
        if (preg_match('/^## ' . $heading . '\s*$(?<body>.*?)(?=^## |\z)/ms', $text, $m) !== 1) {
            return [];
        }
        $lines = [];
        foreach (explode("\n", $m['body']) as $line) {
            $line = rtrim($line);
            if (str_starts_with($line, '- ')) {
                $lines[] = $line;
            }
        }

        return $lines;
    }

    /** The status in any common form, lower-cased, or null when none can be read. */
    private static function statusOf(string $text): ?string
    {
        $forms = [
            '/^\*{0,2}Status:?\*{0,2}:?\s*\*{0,2}(?<s>[A-Za-z]+)/msi',     // Status: X, **Status:** X, **Status**: X
            '/^#{2,3}\s*Status\s*$\s*^\s*\*{0,2}(?<s>[A-Za-z]+)/msi',      // ## Status, then the value on its own line
            '/\A---\s*$.*?^status:\s*"?(?<s>[A-Za-z]+)/msi',                 // front matter
            '/^\|\s*\*{0,2}Status\*{0,2}\s*\|\s*\*{0,2}(?<s>[A-Za-z]+)/msi', // a table row: | **Status** | Accepted |
        ];
        foreach ($forms as $form) {
            if (preg_match($form, $text, $m) === 1) {
                return strtolower($m['s']);
            }
        }

        return null;
    }

    private static function repositoryRoot(): string
    {
        $fromEnvironment = getenv('ADR_REPOSITORY_ROOT');
        if (is_string($fromEnvironment) && $fromEnvironment !== '') {
            return rtrim($fromEnvironment, '/');
        }
        for ($dir = __DIR__; ; $dir = dirname($dir)) {
            if (file_exists($dir . '/.git')) {
                return $dir;
            }
            if (dirname($dir) === $dir) {
                throw new \RuntimeException('no repository root above the test\'s folder; set ADR_REPOSITORY_ROOT');
            }
        }
    }
}
