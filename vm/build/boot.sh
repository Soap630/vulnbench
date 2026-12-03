#!/bin/sh
# PID 1 runs only this launcher. The upstream build runs without privileges.
set -eu
if test -e /mnt/qemu; then mount -o remount,rw /dev/vda /; fi
mount -t proc proc /proc
mount -t sysfs sys /sys
mkdir -p /dev/shm
mount -t tmpfs -o mode=1777 tmpfs /dev/shm
for link in fd:/proc/self/fd stdin:/proc/self/fd/0 stdout:/proc/self/fd/1 stderr:/proc/self/fd/2; do
    path=/dev/${link%%:*}
    if ! test -L "$path" && ! test -e "$path"; then ln -s "${link#*:}" "$path"; fi
done
mkdir -p /dev/pts
mount -t devpts devpts /dev/pts
mount -t tmpfs tmpfs /run
ip link set lo up
mkdir -p /build/home /build/src /build/output
cp -r /mnt/input/. /build/
tar -xf /build/project.tar.gz -C /build/src
rm -f /build/project.tar.gz
chown -R 65534:65534 /build
chmod 1777 /tmp
cd /build/src || exit 1
if test -e /mnt/qemu; then modprobe virtio_console; fi
if test -d /sys/class/virtio-ports && test -e /mnt/qemu; then
    for port in /sys/class/virtio-ports/*; do
        name=$(cat "$port/name")
        case "$name" in
            build.log|artifacts.tar.gz|kernel|status|guest-os) ln -s "/dev/${port##*/}" "/run/$name" ;;
        esac
    done
    result=/run
else
    mkdir -m 0700 /run/collector
    mount -t hostfs none /run/collector
    result=/run/collector/output
fi
status=0
{
    if test -e /mnt/input/install-debs; then
        DEBIAN_FRONTEND=noninteractive apt-get -y -o Acquire::Retries=0 --no-install-recommends \
            install /mnt/input/system-packages/*.deb || status=$?
    fi
    if test "$status" = 0; then
        setpriv --reuid 65534 --regid 65534 --clear-groups --no-new-privs \
            env -i HOME=/build/home PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 \
            /bin/bash -euo pipefail /build/build.sh || status=$?
    fi
} > "$result/build.log" 2>&1
if test "$status" = 0; then
    tar czf - -C /build/output . > "$result/artifacts.tar.gz" || status=$?
fi
. /etc/os-release
printf '%s (%s)\n' "$PRETTY_NAME" "$(uname -m)" > "$result/guest-os"
uname -r > "$result/kernel"
echo "$status" > "$result/status"
sync
/sbin/poweroff -f
