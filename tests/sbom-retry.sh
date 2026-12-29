#!/usr/bin/env bash
# `just sbom` retries a failed buildstream-sbom install, and a failed SBOM
# generation, a bounded number of times each, and fails when every attempt does.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
mkdir scripts bin
cp "$root/Justfile" .
export HOME="$tmp" PATH="$tmp/bin:$PATH"

# Run the real container command locally with no network or retry delays.
printf '#!/bin/sh\n' > scripts/stage-fsdk-version.sh
printf '#!/bin/sh\n' > bin/sleep
cat > bin/podman <<'SCRIPT'
#!/usr/bin/env bash
while [[ "$1" != bash ]]; do shift; done
exec "$@"
SCRIPT
cat > bin/pip <<'SCRIPT'
#!/usr/bin/env bash
attempt=$(( $(cat attempts) + 1 ))
echo "$attempt" > attempts
[[ "$attempt" -gt "$FAIL_TIMES" ]]
SCRIPT
cat > bin/buildstream-sbom <<'SCRIPT'
#!/usr/bin/env bash
attempt=$(( $(cat sbom-attempts) + 1 ))
echo "$attempt" > sbom-attempts
[[ "$attempt" -gt "${SBOM_FAIL_TIMES:-0}" ]] || exit 1
touch generated
SCRIPT
chmod +x scripts/stage-fsdk-version.sh bin/*
git init -q
git -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false \
    commit -q --allow-empty -m 'Test revision'

echo 0 > attempts
echo 0 > sbom-attempts
FAIL_TIMES=2 just sbom || { echo 'sbom should succeed on the third install' >&2; exit 1; }
[[ $(cat attempts) == 3 && -f generated ]] || { echo 'expected 3 installs and an SBOM' >&2; exit 1; }

rm generated
echo 0 > attempts
echo 0 > sbom-attempts
if FAIL_TIMES=99 just sbom; then
    echo 'sbom should fail after three failed installs' >&2
    exit 1
fi
[[ $(cat attempts) == 3 && $(cat sbom-attempts) == 0 && ! -e generated ]] ||
    { echo 'expected 3 installs and no SBOM' >&2; exit 1; }

echo 0 > attempts
echo 0 > sbom-attempts
FAIL_TIMES=0 SBOM_FAIL_TIMES=2 just sbom || { echo 'sbom should succeed on the third generation' >&2; exit 1; }
[[ $(cat attempts) == 1 && $(cat sbom-attempts) == 3 && -f generated ]] ||
    { echo 'expected 1 install, 3 generations and an SBOM' >&2; exit 1; }

rm generated
echo 0 > attempts
echo 0 > sbom-attempts
if FAIL_TIMES=0 SBOM_FAIL_TIMES=99 just sbom; then
    echo 'sbom should fail after three failed generations' >&2
    exit 1
fi
[[ $(cat sbom-attempts) == 3 && ! -e generated ]] || { echo 'expected 3 generations and no SBOM' >&2; exit 1; }
echo 'OK: sbom retry'
