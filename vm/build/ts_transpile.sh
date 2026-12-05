set -x
mkdir -p /build/tsc-pkg /build/output/dist
tar -xzf /build/typescript.tgz -C /build/tsc-pkg
if test -f /build/deps.tar.gz; then
    mkdir -p /build/deps
    tar -xzf /build/deps.tar.gz -C /build/deps
fi
read -r target_files < /build/target
node - /build/tsc-pkg/package/lib/typescript.js /build/output/dist $target_files <<'JS'
const fs = require('fs');
const path = require('path');
const ts = require(process.argv[2]);
const outRoot = process.argv[3];
const files = process.argv.slice(4);

for (const rel of files) {
    if (!fs.existsSync(rel)) {
        throw new Error(`Missing TypeScript file: ${rel}`);
    }
    const source = fs.readFileSync(rel, 'utf8');
    const isTopLevelAwait = /^\s*(?:const|let|var)\s+.*=\s*await\s+/m.test(source);
    const res = ts.transpileModule(source, {
        fileName: rel,
        reportDiagnostics: true,
        compilerOptions: {
            module: isTopLevelAwait ? ts.ModuleKind.ESNext : ts.ModuleKind.CommonJS,
            target: ts.ScriptTarget.ES2022,
            esModuleInterop: true,
            allowJs: true
        }
    });
    const errors = (res.diagnostics || []).filter((d) => d.category === ts.DiagnosticCategory.Error);
    if (errors.length > 0) {
        const msgs = errors.map((d) => ts.flattenDiagnosticMessageText(d.messageText, '\n'));
        throw new Error(`TypeScript syntax error in ${rel}:\n${msgs.join('\n')}`);
    }
    const ext = isTopLevelAwait ? '.mjs' : '.js';
    const outFile = path.join(outRoot, rel.replace(/\.tsx?$/, ext));
    fs.mkdirSync(path.dirname(outFile), { recursive: true });
    fs.writeFileSync(outFile, res.outputText, 'utf8');
    console.log(`Transpiled ${rel} -> ${outFile}`);
}
JS
test -n "$(find /build/output/dist -type f \( -name '*.js' -o -name '*.mjs' \) -print -quit)"
