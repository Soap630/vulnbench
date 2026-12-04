set -x
mkdir -p /build/tsc-pkg /build/output/dist
tar -xzf /build/typescript.tgz -C /build/tsc-pkg
if test -f /build/types-node.tgz; then
    mkdir -p /build/types-pkg/node_modules/@types/node
    tar -xzf /build/types-node.tgz --strip-components=1 -C /build/types-pkg/node_modules/@types/node
fi
read -r target_files < /build/target
TSC=/build/tsc-pkg/package/bin/tsc
TYPE_ROOTS=""
if test -d /build/types-pkg/node_modules/@types; then
    TYPE_ROOTS="--typeRoots /build/types-pkg/node_modules/@types"
fi
# shellcheck disable=SC2086
node "$TSC" \
    --module commonjs \
    --target ES2022 \
    --moduleResolution node \
    --esModuleInterop \
    --skipLibCheck \
    --noEmitOnError \
    $TYPE_ROOTS \
    --outDir /build/output/dist \
    $target_files
test -n "$(find /build/output/dist -type f -name '*.js' -print -quit)"
