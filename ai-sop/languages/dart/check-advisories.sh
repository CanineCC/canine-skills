#!/usr/bin/env sh
# Known vulnerabilities in the resolved pub packages (pubspec.lock), with OSV-Scanner, failing on two things:
#   - an advisory that is not ignored by id in osv-scanner.toml (OSV-Scanner's own exit code);
#   - an ignore in osv-scanner.toml that no longer matches any advisory. OSV-Scanner only warns about that
#     ("has unused ignores", exit 0), so an ignore would outlive its reason; here it fails, and the list can only shrink.
# pub itself only prints advisories (dart pub get) and its `ignored_advisories:` only hides them; neither fails a build.
# Run from the repository root after `dart pub get` (or `flutter pub get`), naming each lock file to scan:
#   sh check-advisories.sh -L pubspec.lock                       (one package, or a pub workspace: one lock at the root)
#   sh check-advisories.sh -L app/pubspec.lock -L tool/pubspec.lock
# The ignores are read from osv-scanner.toml at the repository root. Set OSV_SCANNER when the binary is not on PATH.
set -u
scanner=${OSV_SCANNER:-osv-scanner}
if [ $# -eq 0 ]; then
  echo 'name what to scan: -L pubspec.lock' >&2
  exit 2
fi
if [ -f osv-scanner.toml ]; then set -- --config osv-scanner.toml "$@"; fi
out=$("$scanner" scan source "$@" 2>&1)
code=$?
printf '%s\n' "$out"
if printf '%s\n' "$out" | grep -q 'has unused ignores'; then
  echo 'FAIL: an ignore in osv-scanner.toml no longer matches any advisory (listed above): delete it so the list only shrinks' >&2
  [ "$code" -eq 0 ] && code=1
fi
exit "$code"
