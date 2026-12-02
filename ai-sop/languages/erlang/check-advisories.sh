#!/usr/bin/env sh
# Known vulnerabilities in the dependencies, with OSV-Scanner, failing on two things:
#   - an advisory that is not ignored by id in osv-scanner.toml (OSV-Scanner's own exit code);
#   - an ignore in osv-scanner.toml that no longer matches any advisory. OSV-Scanner only warns about that
#     ("has unused ignores", exit 0), so an ignore would outlive its reason; here it fails, and the list can only shrink.
# OSV-Scanner does not read rebar.lock, so the dependencies are first written as a CycloneDX SBOM by the rebar3_sbom
# plugin ({project_plugins, [rebar3_sbom]} in rebar.config). Run from the repository root (an umbrella: its root):
#   sh check-advisories.sh
# The ignores are read from osv-scanner.toml at the repository root. Set OSV_SCANNER when the binary is not on PATH.
set -u
scanner=${OSV_SCANNER:-osv-scanner}
mkdir -p _build
if ! sbom=$(rebar3 sbom -f -o _build/bom.xml 2>&1); then
  printf '%s\n' "$sbom" >&2
  echo 'FAIL: rebar3 sbom did not write the SBOM: add rebar3_sbom to project_plugins in rebar.config' >&2
  exit 2
fi
# --allow-no-lockfiles: a project without dependencies has an empty SBOM, which is not an error.
set -- --allow-no-lockfiles -L _build/bom.xml
if [ -f osv-scanner.toml ]; then set -- --config osv-scanner.toml "$@"; fi
out=$("$scanner" scan source "$@" 2>&1)
code=$?
printf '%s\n' "$out"
if printf '%s\n' "$out" | grep -q 'has unused ignores'; then
  echo 'FAIL: an ignore in osv-scanner.toml no longer matches any advisory (listed above): delete it so the list only shrinks' >&2
  [ "$code" -eq 0 ] && code=1
fi
exit "$code"
