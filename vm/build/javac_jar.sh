set -x
mkdir -p /build/libs /build/classes /build/output/lib /build/gen-src
if test -f /build/libs.tar.gz; then
    tar -xzf /build/libs.tar.gz -C /build/libs
fi
target_name="app"
if test -s /build/target; then
    read -r target_name < /build/target
fi
src_roots="src/main/java"
if test -s /build/module; then
    read -r src_roots < /build/module
fi
: > /build/java-sources
for src_item in $src_roots; do
    if test -d "$src_item"; then
        res_root="${src_item%/java}/resources"
        # Generate Jenkins localizer Messages.java classes offline from Messages.properties when present
        if test -d "$res_root"; then
            python3 - "$res_root" /build/gen-src <<'PY'
import re, sys
from pathlib import Path

res_root = Path(sys.argv[1])
gen_root = Path(sys.argv[2])

for prop_file in sorted(res_root.rglob("Messages.properties")):
    rel_dir = prop_file.parent.relative_to(res_root)
    pkg = ".".join(rel_dir.parts)
    if not pkg:
        continue
    keys = []
    raw_lines = prop_file.read_text(encoding="utf-8", errors="replace").splitlines()
    logical = []
    buf = ""
    for line in raw_lines:
        s = line.lstrip()
        if not buf and (not s or s.startswith("#") or s.startswith("!")):
            continue
        if line.endswith("\\"):
            buf += line[:-1]
        else:
            logical.append(buf + line)
            buf = ""
    if buf:
        logical.append(buf)
    seen = set()
    for entry in logical:
        m = re.match(r"^\s*([^=:\s]+)\s*[=:]\s*(.*)$", entry)
        if not m:
            continue
        k, v = m.group(1), m.group(2)
        method = re.sub(r"[^A-Za-z0-9_]", "_", k)
        if not method or method[0].isdigit():
            method = "_" + method
        if method in seen:
            continue
        seen.add(method)
        nums = [int(x) for x in re.findall(r"\{(\d+)(?:,[^}]*)?\}", v)]
        arity = (max(nums) + 1) if nums else 0
        keys.append((method, arity))

    out_dir = gen_root / rel_dir
    out_dir.mkdir(parents=True, exist_ok=True)
    lines = [
        f"package {pkg};",
        "import org.jvnet.localizer.Localizable;",
        "import org.jvnet.localizer.ResourceBundleHolder;",
        "public class Messages {",
        "    private static final ResourceBundleHolder holder = ResourceBundleHolder.get(Messages.class);",
    ]
    for method, arity in keys:
        params = ", ".join(f"Object arg{i}" for i in range(arity))
        args = ", ".join(f"arg{i}" for i in range(arity))
        lines.append(f"    public static String {method}({params}) {{ return \"{method}\"; }}")
        lines.append(f"    public static Localizable _{method}({params}) {{ return new Localizable(holder, \"{method}\"{(', ' + args) if args else ''}); }}")
    lines.append("}")
    (out_dir / "Messages.java").write_text("\n".join(lines) + "\n", encoding="utf-8")
PY
        fi
        find "$src_item" -name '*.java' | sort >> /build/java-sources
    elif test -f "$src_item"; then
        printf '%s\n' "$src_item" >> /build/java-sources
    else
        echo "Missing Java source path: $src_item" >&2
        exit 1
    fi
done
find /build/gen-src -name '*.java' | sort >> /build/java-sources
test -s /build/java-sources
SP_ARGS=""
if test -d src/main/java; then
    SP_ARGS="-sourcepath src/main/java"
fi
CP=$(find /build/libs -type f -name '*.jar' | sort | paste -sd: -)
if test -n "$CP"; then
    # shellcheck disable=SC2086
    javac -proc:none -encoding UTF-8 $SP_ARGS -cp "$CP" -d /build/classes @/build/java-sources
else
    # shellcheck disable=SC2086
    javac -proc:none -encoding UTF-8 $SP_ARGS -d /build/classes @/build/java-sources
fi
copied_main_res=false
for src_item in $src_roots; do
    if test -d "$src_item"; then
        res_root="${src_item%/java}/resources"
        if test -d "$res_root"; then
            cp -R "$res_root/." /build/classes/
            copied_main_res=true
        fi
    elif test -f "$src_item" && case "$src_item" in src/main/java/*) true ;; *) false ;; esac; then
        if test "$copied_main_res" = false && test -d src/main/resources; then
            cp -R src/main/resources/. /build/classes/
            copied_main_res=true
        fi
    fi
done
jar --create --file "/build/output/${target_name}.jar" -C /build/classes .
if ls /build/libs/*.jar >/dev/null 2>&1; then
    cp /build/libs/*.jar /build/output/lib/
fi
test -s "/build/output/${target_name}.jar"
