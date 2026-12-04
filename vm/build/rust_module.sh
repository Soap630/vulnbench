set -x
mkdir -p /build/output/src
read -r target_files < /build/target
# Syntax-check every target Rust source file with rustc (--emit=metadata via syntax check or cargo)
for f in $target_files; do
    test -f "$f"
    mkdir -p "/build/output/src/$(dirname "$f")"
    cp "$f" "/build/output/src/$f"
done
if test -f /build/vendor.tar.gz; then
    mkdir -p /build/vendor
    tar -xzf /build/vendor.tar.gz -C /build/vendor
fi
# Build standalone native Linux ELF check harness using rustc / cargo when Cargo.toml is bundled
if test -f /build/harness-Cargo.toml; then
    mkdir -p /build/harness/src /build/harness/.cargo
    cp /build/harness-Cargo.toml /build/harness/Cargo.toml
    cp /build/harness-Cargo.lock /build/harness/Cargo.lock
    cp /build/harness-main.rs /build/harness/src/main.rs
    cat > /build/harness/.cargo/config.toml <<'TOML'
[source.crates-io]
replace-with = "vendored-sources"
[source.vendored-sources]
directory = "/build/vendor"
TOML
    # Copy real upstream target files alongside harness so harness compiles them directly
    for f in $target_files; do
        cp "$f" "/build/harness/src/$(basename "$f")"
    done
    if test -f /build/harness/src/lib.rs && grep -q 'include!("open_scope_extracted.rs")' /build/harness/src/main.rs; then
        python3 - /build/harness/src/lib.rs /build/harness/src/open_scope_extracted.rs <<'PY'
import re, sys
from pathlib import Path
src = Path(sys.argv[1]).read_text(encoding="utf-8")
m = re.search(r"fn\s+open_scope\b", src)
if not m:
    raise SystemExit("fn open_scope not found in lib.rs")
start = m.start()
brace = src.find("{", m.end())
depth = 0
for i in range(brace, len(src)):
    if src[i] == "{":
        depth += 1
    elif src[i] == "}":
        depth -= 1
        if depth == 0:
            Path(sys.argv[2]).write_text(src[start:i + 1] + "\n", encoding="utf-8")
            break
PY
        rm -f /build/harness/src/lib.rs
    fi
    if test -f /build/harness/src/fs.rs && grep -q 'include!("fs_scope_extracted.rs")' /build/harness/src/main.rs; then
        python3 - /build/harness/src/fs.rs /build/harness/src/fs_scope_extracted.rs <<'PY'
import re, sys
from pathlib import Path
src = Path(sys.argv[1]).read_text(encoding="utf-8")
m = re.search(r"let\s+require_literal_leading_dot\s*=\s*(match\s+scope\s*\{)", src)
if not m:
    raise SystemExit("require_literal_leading_dot match block not found in fs.rs")
start = m.start(1)
brace = src.find("{", m.end(1) - 1)
depth = 0
for i in range(brace, len(src)):
    if src[i] == "{":
        depth += 1
    elif src[i] == "}":
        depth -= 1
        if depth == 0:
            Path(sys.argv[2]).write_text(src[start:i + 1] + "\n", encoding="utf-8")
            break
PY
        rm -f /build/harness/src/fs.rs
    fi
    CARGO_HOME=/build/home/cargo cargo build --config /build/harness/.cargo/config.toml --manifest-path /build/harness/Cargo.toml --offline --release --target-dir /build/target-out
    cp /build/target-out/release/harness /build/output/harness
    test -x /build/output/harness
else
    # Pure std rustc syntax check + archive
    tar -czf /build/output/rust-sources.tar.gz -C /build/output/src .
    test -s /build/output/rust-sources.tar.gz
fi
