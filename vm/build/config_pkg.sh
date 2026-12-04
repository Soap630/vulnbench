set -x
read -r target_files < /build/target
python3 - $target_files <<'PY'
import json, sys
from pathlib import Path

for rel in sys.argv[1:]:
    p = Path(rel)
    if not p.is_file():
        raise SystemExit(f"Required config/source file missing: {rel}")
    if p.suffix == ".json":
        json.loads(p.read_text(encoding="utf-8"))
print("Validated config files:", sys.argv[1:])
PY
# shellcheck disable=SC2086
tar -czf /build/output/config-bundle.tar.gz $target_files
test -s /build/output/config-bundle.tar.gz
