set -x
python3 -m venv --without-pip /build/environment
. /build/environment/bin/activate
if test -d /build/wheels; then
    set -- /build/wheels/pip-*.whl
    PYTHONPATH="$1" python -m pip install --no-index --no-deps --ignore-installed "$1"
    export PIP_NO_INDEX=1 PIP_FIND_LINKS=/build/wheels PIP_DISABLE_PIP_VERSION_CHECK=1
    if test -s /build/dependencies.txt; then
        python -m pip install --require-hashes -r /build/dependencies.txt
    fi
fi
read -r target_files < /build/target
mkdir -p /build/output/src
for f in $target_files; do
    test -f "$f"
    python -m py_compile "$f"
    mkdir -p "/build/output/src/$(dirname "$f")"
    cp "$f" "/build/output/src/$f"
done
tar -czf /build/output/py-compiled.tar.gz -C /build/output/src .
test -s /build/output/py-compiled.tar.gz
