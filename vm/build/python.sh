set -x
python3 -m venv --without-pip /build/environment
. /build/environment/bin/activate
set -- /build/wheels/pip-*.whl
PYTHONPATH="$1" python -m pip install --no-index --no-deps --ignore-installed "$1"
export PIP_NO_INDEX=1 PIP_FIND_LINKS=/build/wheels PIP_DISABLE_PIP_VERSION_CHECK=1
export SETUPTOOLS_SCM_PRETEND_VERSION=0.0.0+benchmark POETRY_DYNAMIC_VERSIONING_BYPASS=0.0.0+benchmark
python -m pip install --require-hashes -r /build/dependencies.txt
python -m pip wheel --no-deps --no-build-isolation -w /build/output .
if test -d /build/sdists; then
    python -m pip wheel --no-deps --no-build-isolation -w /build/wheels /build/sdists/*.tar.gz
fi
python -m pip install /build/output/*.whl
python -m pip check
cd /build/home
python -I -c 'import importlib,sys; print(importlib.import_module(sys.argv[1]).__file__)' "$(cat /build/module)"
