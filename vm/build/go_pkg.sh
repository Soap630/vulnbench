set -x
if test -f /build/go.tar.gz; then
    tar -xzf /build/go.tar.gz -C /build/home
    export GOROOT=/build/home/go
    export PATH="/build/home/go/bin:$PATH"
fi
export GOPATH=/build/gopath
export GOMODCACHE=/build/gomodcache
export GOCACHE=/build/gocache
export GOTOOLCHAIN=local GOPROXY=off GOSUMDB=off GOWORK=off GOMAXPROCS=2
mkdir -p "$GOPATH" "$GOMODCACHE" "$GOCACHE" /build/output
if test -f /build/gomodcache.tar.gz; then
    tar -xzf /build/gomodcache.tar.gz -C "$GOMODCACHE"
fi
if test -f /build/module; then
    cd "$(cat /build/module)"
fi
if test -f vendor/modules.txt; then
    export GOFLAGS=-mod=vendor
fi
read -r pkg < /build/target
go build -buildvcs=false -o /build/output/pkg.a "$pkg"
test -s /build/output/pkg.a
