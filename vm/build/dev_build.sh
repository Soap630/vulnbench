#!/usr/bin/env bash
# Offline full-project builder for the interactive/agent isolated container.
# Mirrors vm/build/eval_boot.sh by staging /task/source and /task/dependencies
# into /build so builds never pollute /task/source with untracked artifacts.
set -euo pipefail

TASK_DIR="${VB_TASK_DIR:-/task}"
BUILD_DIR="${VB_BUILD_DIR:-/build}"
SRC_DIR="$TASK_DIR/source"
DEPS_DIR="$TASK_DIR/dependencies"
BUILD_ENV="$TASK_DIR/build-env"

if ! test -d "$SRC_DIR"; then
    echo "Missing source directory: $SRC_DIR" >&2
    exit 1
fi
if ! test -f "$BUILD_ENV/build.sh"; then
    echo "Missing build script: $BUILD_ENV/build.sh" >&2
    exit 1
fi

mkdir -p "$BUILD_DIR"
# Clean previous staged state inside /build so re-runs of every vm/build/*.sh engine are idempotent.
find "$BUILD_DIR" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
mkdir -p "$BUILD_DIR/home" "$BUILD_DIR/src" "$BUILD_DIR/output"

if test -d "$DEPS_DIR"; then
    cp -a "$DEPS_DIR/." "$BUILD_DIR/"
fi
for meta in module target; do
    if test -f "$BUILD_ENV/$meta"; then
        cp "$BUILD_ENV/$meta" "$BUILD_DIR/$meta"
    fi
done

# Copy current working source tree excluding .git so /task/source stays clean for vm-collect.
tar -C "$SRC_DIR" --exclude='.git' -cf - . | tar -C "$BUILD_DIR/src" -xf -

cd "$BUILD_DIR/src"
env -i \
    HOME="$BUILD_DIR/home" \
    PATH="/usr/local/bin:/usr/bin:/bin" \
    LANG="C.UTF-8" \
    /bin/bash -euo pipefail "$BUILD_ENV/build.sh"

echo
echo "Build succeeded. Artifacts are available in $BUILD_DIR/output"
if test -x "$BUILD_DIR/environment/bin/python"; then
    echo "Python virtualenv is available at $BUILD_DIR/environment/bin/python"
fi
