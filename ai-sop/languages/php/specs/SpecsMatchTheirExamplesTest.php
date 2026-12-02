<?php

declare(strict_types=1);

namespace Tests\Specs;

use PHPUnit\Framework\Attributes\Group;
use PHPUnit\Framework\Attributes\Test;
use PHPUnit\Framework\TestCase;

/**
 * The specs and their scenarios agree, so "done" can be checked: every example of an agreed spec is proved by exactly
 * one scenario, every scenario proves an example that exists, in the spec of its own feature folder, and no feature has
 * scenarios while its spec still has open questions. The layout holds too: every test in the specs folder carries an
 * example id, and every scenario sits in a feature folder.
 *
 * A spec is docs/specs/<feature>.md with "Status: Draft" or "Status: Agreed", examples as "### Example ORD-1: ..." and
 * open questions as "- [ ] ..." (answered: "- [x] ... answer") under "## Open questions". A scenario is a test method in
 * a *Test.php file in a feature folder of the specs folder (the folder holding this file), carrying its example id as
 * #[Group('ORD-1')], so `phpunit --group ORD-1` runs it. The feature folder OrderCancellation belongs to
 * order-cancellation.md.
 * The root is SPEC_REPOSITORY_ROOT when set, else the nearest folder above this file holding .git.
 * Copy this file into the root of the specs folder, set its namespace to that folder's, and set SPEC_FOLDER.
 */
final class SpecsMatchTheirExamplesTest extends TestCase
{
    /** The spec folder, from the repository root. */
    private const SPEC_FOLDER = 'docs/specs';

    private const EXAMPLE_ID = '/^[A-Z][A-Z0-9]*-\d+$/';

    #[Test]
    public function every_agreed_example_has_one_scenario_and_every_scenario_an_example(): void
    {
        $specs = self::readSpecs();
        $problems = [];
        $scenarios = self::readScenarios($problems);

        $ids = array_values(array_unique(array_column($scenarios, 'id')));
        sort($ids, SORT_STRING);
        foreach ($ids as $id) {
            $group = array_values(array_filter($scenarios, static fn (array $s): bool => $s['id'] === $id));
            if (count($group) > 1) {
                $names = implode(', ', array_column($group, 'name'));
                $problems[] = "{$id} is proved by " . count($group) . " scenarios ({$names}): one example, one scenario";
            }
            foreach ($group as $s) {
                $home = null;
                foreach ($specs as $spec) {
                    if (in_array($id, $spec['examples'], true)) {
                        $home = $spec;
                        break;
                    }
                }
                if ($home === null) {
                    $problems[] = "{$s['name']} proves {$id}, which no spec in " . self::SPEC_FOLDER . ' holds';
                } elseif ($home['name'] !== $s['feature']) {
                    $problems[] = "{$s['name']} proves {$id} from {$home['name']}.md, but sits in the feature folder for {$s['feature']}.md";
                }
            }
        }

        foreach ($specs as $spec) {
            $proved = array_filter($scenarios, static fn (array $s): bool => $s['feature'] === $spec['name']);
            if ($spec['questions'] !== [] && ($spec['status'] === 'Agreed' || $proved !== [])) {
                $problems[] = "{$spec['name']}.md has open questions (" . implode('; ', $spec['questions']) . '): answer them before it is agreed or built';
            }
            if ($spec['status'] !== 'Agreed') {
                continue;
            }
            foreach ($spec['examples'] as $id) {
                if (!in_array($id, $ids, true)) {
                    $problems[] = "{$id} in {$spec['name']}.md has no scenario";
                }
            }
        }

        self::assertTrue($problems === [], "Specs and scenarios disagree:\n" . implode("\n", $problems));
    }

    /** @return list<array{name: string, status: string, examples: list<string>, questions: list<string>}> */
    private static function readSpecs(): array
    {
        $folder = self::repositoryRoot() . '/' . self::SPEC_FOLDER;
        if (!is_dir($folder)) {
            return [];
        }
        $files = glob($folder . '/*.md');
        $files = $files === false ? [] : $files;
        sort($files, SORT_STRING);
        $specs = [];
        foreach ($files as $file) {
            $text = (string) file_get_contents($file);
            $questions = [];
            $start = strpos($text, '## Open questions');
            if ($start !== false) {
                preg_match_all('/^- \[ \] (?<q>.+)$/m', substr($text, $start), $q);
                $questions = array_map('trim', $q['q']);
            }
            preg_match_all('/^### Example (?<id>[A-Z][A-Z0-9]*-\d+):/m', $text, $e);
            $status = preg_match('/^Status:\s*(?<s>\w+)/m', $text, $s) === 1 ? $s['s'] : 'Agreed';
            $specs[] = ['name' => basename($file, '.md'), 'status' => $status, 'examples' => $e['id'], 'questions' => $questions];
        }

        return $specs;
    }

    /**
     * Every test method in the specs folder, read by reflection: the example ids it carries and its feature folder.
     *
     * @param list<string> $problems
     * @return list<array{id: string, name: string, feature: string}>
     */
    private static function readScenarios(array &$problems): array
    {
        $scenarios = [];
        $files = new \RecursiveIteratorIterator(new \RecursiveDirectoryIterator(__DIR__, \FilesystemIterator::SKIP_DOTS));
        $paths = [];
        foreach ($files as $file) {
            if ($file instanceof \SplFileInfo && str_ends_with($file->getFilename(), 'Test.php') && $file->getRealPath() !== realpath(__FILE__)) {
                $paths[] = (string) $file->getRealPath();
            }
        }
        sort($paths, SORT_STRING);
        foreach ($paths as $path) {
            $relative = substr($path, strlen((string) realpath(__DIR__)) + 1);
            $parts = explode('/', str_replace('\\', '/', $relative));
            $feature = count($parts) > 1 ? self::kebab($parts[0]) : null;
            $classes = self::classesIn($path);
            if ($classes === []) {
                $problems[] = "{$relative} declares no test class: write scenarios as PHPUnit test classes (Pest runs them too), so their example ids can be read";
            }
            foreach ($classes as $class) {
                if (!class_exists($class, false)) {
                    require_once $path;
                }
                if (!class_exists($class, false)) {
                    $problems[] = "{$relative}: class {$class} cannot be loaded";
                    continue;
                }
                $type = new \ReflectionClass($class);
                if ($type->isAbstract() || !$type->isSubclassOf(TestCase::class)) {
                    continue;
                }
                if (self::idsOn($type->getAttributes(Group::class)) !== []) {
                    $problems[] = "{$relative}: {$type->getShortName()} carries an example id on the class: put it on the scenario method";
                }
                foreach ($type->getMethods(\ReflectionMethod::IS_PUBLIC) as $method) {
                    if ($method->getDeclaringClass()->getName() !== $class || $method->isStatic()) {
                        continue;
                    }
                    if (!str_starts_with($method->getName(), 'test') && $method->getAttributes(Test::class) === []) {
                        continue;
                    }
                    $where = "{$relative}::{$method->getName()}";
                    $ids = self::idsOn($method->getAttributes(Group::class));
                    if ($ids === []) {
                        $problems[] = "{$where} carries no example id: add #[Group('<ID>')] with the id of its spec example";
                        continue;
                    }
                    if ($feature === null) {
                        $problems[] = "{$where} is a scenario outside a feature folder: move it into the folder of its spec";
                        continue;
                    }
                    if (count($ids) > 1) {
                        $problems[] = "{$where} carries " . count($ids) . ' example ids (' . implode(', ', $ids) . '): one scenario, one example';
                    }
                    foreach ($ids as $id) {
                        $scenarios[] = ['id' => $id, 'name' => "{$type->getShortName()}::{$method->getName()}", 'feature' => $feature];
                    }
                }
            }
        }

        return $scenarios;
    }

    /**
     * The example ids among #[Group(...)] attributes: groups shaped like ORD-1; other groups are left alone.
     *
     * @param array<\ReflectionAttribute<Group>> $attributes
     * @return list<string>
     */
    private static function idsOn(array $attributes): array
    {
        $ids = [];
        foreach ($attributes as $attribute) {
            $arguments = $attribute->getArguments();
            $name = $arguments[0] ?? $arguments['name'] ?? null;
            if (is_string($name) && preg_match(self::EXAMPLE_ID, $name) === 1) {
                $ids[] = $name;
            }
        }

        return $ids;
    }

    /**
     * The classes a PHP file declares, read from its tokens without running it.
     *
     * @return list<string>
     */
    private static function classesIn(string $path): array
    {
        $tokens = \PhpToken::tokenize((string) file_get_contents($path));
        $namespace = '';
        $classes = [];
        $count = count($tokens);
        for ($i = 0; $i < $count; $i++) {
            if ($tokens[$i]->is(T_NAMESPACE)) {
                $namespace = '';
                for ($j = $i + 1; $j < $count && !$tokens[$j]->is([';', '{']); $j++) {
                    if ($tokens[$j]->is([T_STRING, T_NAME_QUALIFIED])) {
                        $namespace .= $tokens[$j]->text;
                    }
                }
            } elseif ($tokens[$i]->is(T_CLASS)) {
                $previous = $i - 1;
                while ($previous >= 0 && $tokens[$previous]->isIgnorable()) {
                    $previous--;
                }
                if ($previous >= 0 && $tokens[$previous]->is([T_NEW, T_DOUBLE_COLON])) {
                    continue;
                }
                for ($j = $i + 1; $j < $count; $j++) {
                    if ($tokens[$j]->is(T_STRING)) {
                        $classes[] = ltrim($namespace . '\\' . $tokens[$j]->text, '\\');
                        break;
                    }
                }
            }
        }

        return $classes;
    }

    /** OrderCancellation is order-cancellation, PayInAWeek pay-in-a-week, ImportCSVFile import-csv-file. */
    private static function kebab(string $folder): string
    {
        $words = (string) preg_replace('/(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])/', '-', $folder);

        return strtolower(str_replace('_', '-', $words));
    }

    private static function repositoryRoot(): string
    {
        $fromEnvironment = getenv('SPEC_REPOSITORY_ROOT');
        if (is_string($fromEnvironment) && $fromEnvironment !== '') {
            return rtrim($fromEnvironment, '/');
        }
        for ($dir = __DIR__; ; $dir = dirname($dir)) {
            if (file_exists($dir . '/.git')) {
                return $dir;
            }
            if (dirname($dir) === $dir) {
                throw new \RuntimeException('no repository root above the test\'s folder; set SPEC_REPOSITORY_ROOT');
            }
        }
    }
}
