<?php

declare(strict_types=1);

namespace Tests\Architecture;

use PHPat\Selector\Selector;
use PHPat\Test\Attributes\TestRule;
use PHPat\Test\Builder\Rule;
use PHPat\Test\PHPat;

/**
 * The architecture decisions as PHPat rules, checked by PHPStan on every run. One method per rule, its name starting with
 * the ADR (PHPStan prints it before every breach with `phpat.show_rule_names: true`), its reason in because().
 * Today's breaches are in architecture-exceptions.neon (a PHPStan baseline, one entry per file and breach); a new breach
 * fails naming the rule, and an exception that matches nothing any more fails too ("was not matched in reported
 * errors", or a count that no longer fits), so the list only shrinks.
 * Copy this file into the test folder (keep the name: a *Test.php name would make PHPUnit read it as a test), set its
 * namespace to that folder's, replace the example rules, and register the class in phpstan.neon as a service tagged
 * phpat.test.
 */
final class ArchitectureRules
{
    #[TestRule]
    public function ADR_0004_models_know_nothing_about_how_they_are_stored(): Rule
    {
        return PHPat::rule()
            ->classes(Selector::inNamespace('App\Model'))
            ->shouldNotDependOn()
            ->classes(Selector::inNamespace('App\Store'), Selector::inNamespace('Doctrine\DBAL'))
            ->because('ADR-0004 models know nothing about how they are stored');
    }

    #[TestRule]
    public function ADR_0002_the_domain_depends_on_nothing_outward(): Rule
    {
        return PHPat::rule()
            ->classes(Selector::inNamespace('App\Domain'))
            ->canOnlyDependOn()
            ->classes(Selector::inNamespace('App\Domain'), Selector::inNamespace('Psr\Clock'), Selector::isStandardClass())
            ->because('ADR-0002 the domain depends on nothing outward');
    }
}
