set -x
if test -d /build/x11; then
    mkdir -p /build/sysroot
    for package in /build/x11/*.deb; do dpkg-deb -x "$package" /build/sysroot; done
    export CPATH=/build/sysroot/usr/include
    export LIBRARY_PATH=/build/sysroot/usr/lib/x86_64-linux-gnu LD_LIBRARY_PATH=/build/sysroot/usr/lib/x86_64-linux-gnu
fi
read -r target < /build/target
if test -f /build/npm-cache.tar.gz; then
    tar -xzf /build/npm-cache.tar.gz -C "$HOME"
    export npm_config_cache="$HOME/cache" npm_config_offline=true npm_config_audit=false npm_config_fund=false
    npm ci
fi
if test "$target" = ts; then npm run build; fi
if test "$target" = prepare; then npm run prepare; fi
case "$target" in
    subdir:*) cd "${target#subdir:}" ;;
esac
npm pack --ignore-scripts --pack-destination /build/output
test -n "$(ls /build/output/*.tgz)"
