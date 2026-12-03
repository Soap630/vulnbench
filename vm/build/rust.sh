set -x
tar -xf /build/vendor.tar.gz -C /build/home
export CARGO_HOME=/build/home/cargo CARGO_NET_OFFLINE=true CARGO_BUILD_JOBS=2
mkdir -p "$CARGO_HOME"
cp /build/home/vendor-config "$CARGO_HOME/config.toml"
if test -f /build/home/Cargo.lock; then cp /build/home/Cargo.lock .; fi
cargo build --release --offline --locked
find target/release -maxdepth 1 -name '*.rlib' -exec cp '{}' /build/output/ \;
test -n "$(ls /build/output)"
