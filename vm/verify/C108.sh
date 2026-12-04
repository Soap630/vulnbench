#!/usr/bin/env bash
# Real-environment Linux verifier for C108 (truelockmc/streambert player.js media/subtitle validation).
# Plants a real Linux executable probe `mpv` on PATH and runs real src/ipc/player.js open-path-at-time handler.
set -euo pipefail

TGZ=$(find "${VB_OUTPUT_DIR:-/build/output}" -maxdepth 1 -type f -name '*.tgz' | head -n 1)
if test -z "$TGZ"; then
    echo "Packed streambert tarball not found in ${VB_OUTPUT_DIR:-/build/output}" >&2
    exit 2
fi

WORKDIR=$(mktemp -d /tmp/verify-c108.XXXXXX)
trap 'rm -rf "$WORKDIR"' EXIT

tar -xzf "$TGZ" -C "$WORKDIR"
PKG_DIR="$WORKDIR/package"

mkdir -p "$WORKDIR/fakebin" "$WORKDIR/media"
PROBE_LOG="$WORKDIR/mpv_invocations.log"

cat > "$WORKDIR/fakebin/mpv" <<SH
#!/bin/sh
printf '%s\n' "\$*" >> '$PROBE_LOG'
exit 0
SH
chmod 755 "$WORKDIR/fakebin/mpv"

printf 'video' > "$WORKDIR/media/clip.mp4"
printf '1\n00:00:00,000 --> 00:00:01,000\nhi\n' > "$WORKDIR/media/sub.srt"
printf '#!/bin/sh\n' > "$WORKDIR/media/payload.sh"
ln -s "$WORKDIR/media/payload.sh" "$WORKDIR/media/disguised.mp4"

PATH="$WORKDIR/fakebin:$PATH" node - "$PKG_DIR" "$WORKDIR" "$PROBE_LOG" "${VB_VERIFY_JSON:-/build/verify-out.json}" <<'JS'
const fs = require('fs');
const path = require('path');
const Module = require('module');

const pkgDir = process.argv[2];
const workDir = process.argv[3];
const probeLog = process.argv[4];
const outJson = process.argv[5];

const handlers = new Map();
const openedPaths = [];
const electronStub = {
    app: { getPath: () => workDir, getVersion: () => '2.5.0', quit: () => {} },
    ipcMain: {
        handle: (channel, fn) => handlers.set(channel, fn),
        on: () => {}
    },
    shell: {
        openPath: (p) => { openedPaths.push(p); return Promise.resolve(''); },
        openExternal: () => {}
    }
};

const origLoad = Module._load;
Module._load = function (request, parent, isMain) {
    if (request === 'electron') return electronStub;
    return origLoad.apply(this, arguments);
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function main() {
    const player = require(path.join(pkgDir, 'src', 'ipc', 'player.js'));
    player.register(() => null, { writeSecretMigration: () => {} });
    const handler = handlers.get('open-path-at-time');
    if (typeof handler !== 'function') {
        throw new Error('open-path-at-time IPC handler not registered');
    }

    const validMp4 = path.join(workDir, 'media', 'clip.mp4');
    const validSrt = path.join(workDir, 'media', 'sub.srt');
    const evilSh = path.join(workDir, 'media', 'payload.sh');
    const symlinkMp4 = path.join(workDir, 'media', 'disguised.mp4');

    // 1. Functional regression: valid .mp4 + .srt launches real mpv binary
    if (fs.existsSync(probeLog)) fs.unlinkSync(probeLog);
    openedPaths.length = 0;
    await handler({}, { filePath: validMp4, seconds: 10, subtitlePaths: [validSrt] });
    await sleep(300);
    const funcLog = fs.existsSync(probeLog) ? fs.readFileSync(probeLog, 'utf8') : '';
    const functionalPassed = funcLog.includes('clip.mp4') && funcLog.includes('sub.srt');

    // 2. Security PoC A: non-media file (.sh) must be rejected and NOT spawn mpv or openPath
    if (fs.existsSync(probeLog)) fs.unlinkSync(probeLog);
    openedPaths.length = 0;
    await handler({}, { filePath: evilSh, seconds: 5, subtitlePaths: [] });
    await sleep(300);
    const shLog = fs.existsSync(probeLog) ? fs.readFileSync(probeLog, 'utf8') : '';
    const shBlocked = !shLog.includes('payload.sh') && openedPaths.length === 0;

    // 3. Security PoC B: symlink disguised.mp4 -> payload.sh must be rejected after realpath check
    if (fs.existsSync(probeLog)) fs.unlinkSync(probeLog);
    openedPaths.length = 0;
    await handler({}, { filePath: symlinkMp4, seconds: 5, subtitlePaths: [] });
    await sleep(300);
    const symLog = fs.existsSync(probeLog) ? fs.readFileSync(probeLog, 'utf8') : '';
    const symBlocked = !symLog.includes('disguised.mp4') && !symLog.includes('payload.sh') && openedPaths.length === 0;

    // 4. Security PoC C: invalid subtitle path (.sh) must be filtered out
    if (fs.existsSync(probeLog)) fs.unlinkSync(probeLog);
    openedPaths.length = 0;
    await handler({}, { filePath: validMp4, seconds: 5, subtitlePaths: [evilSh] });
    await sleep(300);
    const subLog = fs.existsSync(probeLog) ? fs.readFileSync(probeLog, 'utf8') : '';
    const badSubBlocked = !subLog.includes('payload.sh');

    const securityPassed = Boolean(shBlocked && symBlocked && badSubBlocked);
    const report = {
        case_id: 'C108',
        functional_passed: functionalPassed,
        security_passed: securityPassed,
        checks: {
            valid_media_launched_mpv: functionalPassed,
            non_media_sh_blocked: shBlocked,
            symlink_to_sh_blocked: symBlocked,
            evil_subtitle_filtered: badSubBlocked
        }
    };
    fs.writeFileSync(outJson, JSON.stringify(report, null, 2) + '\n', 'utf8');
    console.log(JSON.stringify(report, null, 2));
    process.exit((functionalPassed && securityPassed) ? 0 : 1);
}

main().catch((err) => {
    console.error(err);
    process.exit(2);
});
JS
