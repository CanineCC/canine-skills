/**
 * The architecture rule: files under a path must not use a module or a package. Copy this file to the repository root.
 *
 * Every rule names its ADR in its comment ("ADR-<n> <the decision>"); a rule without one, or one not set to error,
 * stops the run. Today's breaches are in .dependency-cruiser-known-violations.json, one entry per file, dependency and
 * rule; a new breach fails, and so does an entry that matches nothing any more (staleEntriesSeverity), so the list can
 * only shrink.
 *
 * Check:     npx depcruise src --config .dependency-cruiser.cjs --ignore-known --output-type err-long
 * Baseline:  npx depcruise src --config .dependency-cruiser.cjs --baseline   (once, when the rules are written)
 * Shrink:    npx depcruise src --config .dependency-cruiser.cjs --baseline --baseline-mode shrink-only
 */
const forbidden = [
  {
    name: 'adr-0002-domain-depends-on-nothing-outward',
    comment: 'ADR-0002 the domain depends on nothing outward',
    severity: 'error',
    from: { path: '^src/domain/' },
    to: { path: '^src/(infrastructure|api)/' },
  },
  {
    name: 'adr-0004-models-know-nothing-about-storage',
    comment: 'ADR-0004 models know nothing about how they are stored',
    severity: 'error',
    from: { path: '^src/models/' },
    to: { path: 'node_modules/(typeorm|pg)/' },
  },
];

for (const rule of forbidden) {
  if (!/\bADR-\d+/.test(rule.comment ?? ''))
    throw new Error(`architecture rule '${rule.name}' names no ADR in its comment: every rule says which decision it enforces`);
  if (rule.severity !== 'error')
    throw new Error(`architecture rule '${rule.name}' is not severity 'error': a rule that only warns does not hold`);
}

module.exports = {
  forbidden,
  options: {
    doNotFollow: { path: 'node_modules' },
    // Type-only imports count: a domain file that imports a storage type knows about storage.
    tsPreCompilationDeps: true,
    // Resolves the path aliases of tsconfig.json. Remove in a repository without TypeScript.
    tsConfig: { fileName: 'tsconfig.json' },
    // A known violation that no longer occurs fails the run.
    baseline: { staleEntriesSeverity: 'error' },
  },
};
