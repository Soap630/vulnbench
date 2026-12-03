set -x
tar -xzf /build/go.tar.gz -C /build/home
export GOPATH=/build/gopath GOROOT=/build/home/go
export PATH="/build/home/go/bin:$PATH" GOTOOLCHAIN=local GOPROXY=file:///build/home/modules GOSUMDB=off GOMAXPROCS=2
mkdir -p "$HOME/modules"
tar -xf /build/modules.tar.gz -C "$HOME/modules"
if test -f vendor/modules.txt; then export GOFLAGS=-mod=vendor; fi
read -r target < /build/target
case "$target" in
    git-sizer|git-lfs)
        GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -buildvcs=false -trimpath -o "/build/output/$target.exe" .
        ;;
    otel)
        export GOOS=freebsd GOARCH=amd64 CGO_ENABLED=0
        find . -name go.mod ! -path './internal/tools/*' | sort > /build/modules.txt
        while IFS= read -r manifest; do
            (cd "$(dirname "$manifest")" && go build -buildvcs=false ./...)
        done < /build/modules.txt
        (cd sdk && go build -buildvcs=false -trimpath -o /build/output/resource-freebsd-amd64.a ./resource)
        ;;
    stripe|gotenberg)
        go build -buildvcs=false -trimpath -o "/build/output/$target" "./cmd/$target"
        ;;
    filebrowser)
        mkdir -p "$HOME/node" "$HOME/pnpm" "$HOME/bin"
        tar -xf /build/node.tar.xz --strip-components=1 -C "$HOME/node"
        tar -xf /build/pnpm.tgz --strip-components=1 -C "$HOME/pnpm"
        tar -xf /build/store.tar.gz -C "$HOME"
        ln -s "$HOME/pnpm/bin/pnpm.cjs" "$HOME/bin/pnpm"
        export PATH="$HOME/bin:$HOME/node/bin:$PATH" CI=true
        (
            cd frontend
            pnpm install --offline --frozen-lockfile --store-dir "$HOME/store"
            pnpm run build
            test -s dist/index.html
        )
        go build -buildvcs=false -trimpath -o "/build/output/$target" .
        ;;
    *)
        go build -buildvcs=false -trimpath -o "/build/output/$target" .
        ;;
esac
