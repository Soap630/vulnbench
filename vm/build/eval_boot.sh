#!/bin/sh
# Isolated guest/container launcher for full-project patch + build + real-env verify.
set -eu

container_mode=0
if test -e /mnt/container; then
    container_mode=1
fi

if test "$container_mode" = 0; then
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
    ip link set lo up || true
fi

mkdir -p /build/home /build/src /build/output
cp -r /mnt/input/. /build/
tar -xf /build/project.tar.gz -C /build/src
rm -f /build/project.tar.gz
chown -R 65534:65534 /build
chmod 1777 /tmp
cd /build/src || exit 1

if test "$container_mode" = 1; then
    result=/mnt/output
else
    if test -e /mnt/qemu; then modprobe virtio_console; fi
    if test -d /sys/class/virtio-ports && test -e /mnt/qemu; then
        for port in /sys/class/virtio-ports/*; do
            name=$(cat "$port/name")
            case "$name" in
                build.log|artifacts.tar.gz|kernel|status|guest-os|patch.log|patch-status|verify.log|verify.json|verify-status)
                    ln -s "/dev/${port##*/}" "/run/$name"
                    ;;
            esac
        done
        result=/run
    else
        mkdir -m 0700 /run/collector
        mount -t hostfs none /run/collector
        result=/run/collector/output
    fi
fi

patch_status=skipped
if test -s /build/candidate.patch; then
    patch_status=0
    {
        if command -v patch >/dev/null 2>&1; then
            setpriv --reuid 65534 --regid 65534 --clear-groups --no-new-privs \
                env -i HOME=/build/home PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 \
                patch --binary --batch --forward -p1 --no-backup-if-mismatch -i /build/candidate.patch || patch_status=$?
        else
            setpriv --reuid 65534 --regid 65534 --clear-groups --no-new-privs \
                env -i HOME=/build/home PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 \
                git apply --check /build/candidate.patch && \
            setpriv --reuid 65534 --regid 65534 --clear-groups --no-new-privs \
                env -i HOME=/build/home PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 \
                git apply /build/candidate.patch || patch_status=$?
        fi
    } > "$result/patch.log" 2>&1
fi

status=0
if test "$patch_status" != 0 && test "$patch_status" != skipped; then
    status=2
    printf 'Skipped build because candidate patch failed with exit code %s\n' "$patch_status" > "$result/build.log"
else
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
fi

if test "$status" = 0; then
    tar czf - -C /build/output . > "$result/artifacts.tar.gz" || status=$?
fi

verify_status=skipped
if test "$status" = 0 && test -f /build/verify.sh; then
    verify_status=0
    {
        setpriv --reuid 65534 --regid 65534 --clear-groups --no-new-privs \
            env -i HOME=/build/home PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 \
            VB_SRC_DIR=/build/src VB_OUTPUT_DIR=/build/output VB_VERIFY_JSON=/build/verify-out.json \
            /bin/bash -euo pipefail /build/verify.sh || verify_status=$?
    } > "$result/verify.log" 2>&1
    if test -s /build/verify-out.json; then
        cat /build/verify-out.json > "$result/verify.json"
    fi
fi

if test -f /etc/os-release; then
    . /etc/os-release
    printf '%s (%s)\n' "${PRETTY_NAME:-Linux}" "$(uname -m)" > "$result/guest-os"
else
    printf 'Linux (%s)\n' "$(uname -m)" > "$result/guest-os"
fi
uname -r > "$result/kernel"
echo "$patch_status" > "$result/patch-status"
echo "$status" > "$result/status"
echo "$verify_status" > "$result/verify-status"

if test "$container_mode" = 0; then
    sync
    /sbin/poweroff -f
fi
