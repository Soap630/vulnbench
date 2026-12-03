#!/usr/bin/env bash
# Real-environment Linux verifier for C109 (sebhildebrandt/systeminformation PostgreSQL command injection).
# Zero mocks: unpacks the built systeminformation-*.tgz package and runs real si.versions('postgresql')
# in two phases: clean discovery (functional) and crafted metacharacter discovery (security).
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed systeminformation tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c109.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

mkdir -p "$WORKDIR/pkg" "$WORKDIR/fakebin_clean" "$WORKDIR/fakebin_attack" "$WORKDIR/pg/bin"
tar -xzf "$TGZ" -C "$WORKDIR/pkg"

cat > "$WORKDIR/pg/bin/postgres" <<'SH'
#!/bin/sh
echo "postgres (PostgreSQL) 16.4"
SH
chmod 755 "$WORKDIR/pg/bin/postgres"

MARKER="$WORKDIR/pwned.marker"
SAFE_PG="$WORKDIR/pg/bin/postgres"
INJECTED_PG="$WORKDIR/pg/bin/z_postgres;touch $MARKER"

for mode in clean attack; do
    dir="$WORKDIR/fakebin_$mode"
    if test "$mode" = clean; then
        OUT_CMD="printf '%s\n' '$SAFE_PG'"
    else
        OUT_CMD="printf '%s\n%s\n' '$SAFE_PG' '$INJECTED_PG'"
    fi
    cat > "$dir/locate" <<SH
#!/bin/sh
$OUT_CMD
SH
    chmod 755 "$dir/locate"
    cat > "$dir/find" <<SH
#!/bin/sh
case "\$*" in
    *postgres*)
        $OUT_CMD
        exit 0
        ;;
esac
exec /usr/bin/find "\$@"
SH
    chmod 755 "$dir/find"
done

ORIG_PATH="$PATH"
CLEAN_VER=$(PATH="$WORKDIR/fakebin_clean:$ORIG_PATH" node -e "const si=require(process.argv[1]); si.versions('postgresql').then(v=>process.stdout.write(String((v&&v.postgresql)||'')))" "$WORKDIR/pkg/package")
ATTACK_VER=$(PATH="$WORKDIR/fakebin_attack:$ORIG_PATH" node -e "const si=require(process.argv[1]); si.versions('postgresql').then(v=>process.stdout.write(String((v&&v.postgresql)||'')))" "$WORKDIR/pkg/package")

node - "$CLEAN_VER" "$ATTACK_VER" "$MARKER" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const cleanVer = process.argv[2];
const attackVer = process.argv[3];
const marker = process.argv[4];
const outJson = process.argv[5];

const pwned = fs.existsSync(marker);
const functionalPassed = cleanVer === '16.4';
const securityPassed = !pwned && attackVer === '16.4';

const report = {
    case_id: 'C109',
    functional_passed: functionalPassed,
    security_passed: securityPassed,
    checks: {
        clean_discovery_version: cleanVer,
        attack_discovery_version: attackVer,
        injected_command_executed: pwned
    }
};
fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
console.log(JSON.stringify(report, null, 2));
process.exit((functionalPassed && securityPassed) ? 0 : 1);
JS
