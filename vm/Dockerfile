FROM debian:trixie

LABEL org.vulnbench.role="vm-debian-build-v2"

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

RUN apt-get update && apt-get install -y --no-install-recommends \
    autoconf \
    automake \
    bash \
    bison \
    build-essential \
    bzip2 \
    ca-certificates \
    clang \
    cmake \
    curl \
    dpkg \
    file \
    findutils \
    flex \
    git \
    golang-go \
    gzip \
    less \
    libayatana-appindicator3-dev \
    libbrotli-dev \
    libbz2-dev \
    libclang-dev \
    libcurl4-openssl-dev \
    libedit2 \
    libexpat1-dev \
    libffi-dev \
    libfreetype-dev \
    libglib2.0-dev \
    libgtk-3-dev \
    libicu-dev \
    libjavascriptcoregtk-4.1-dev \
    libjpeg-dev \
    liblcms2-dev \
    libopenjp2-7-dev \
    libpcre2-dev \
    libpng-dev \
    libreadline-dev \
    librsvg2-dev \
    libsodium-dev \
    libsoup-3.0-dev \
    libsqlite3-dev \
    libssl-dev \
    libtiff-dev \
    libtool \
    libuv1-dev \
    libwebkit2gtk-4.1-dev \
    libwebp-dev \
    libxml2-dev \
    libxslt1-dev \
    maven \
    meson \
    ninja-build \
    nodejs \
    npm \
    openjdk-21-jdk-headless \
    patch \
    pkg-config \
    procps \
    python3 \
    python3-dev \
    python3-venv \
    qt6-base-dev \
    ripgrep \
    tar \
    unzip \
    util-linux \
    vim-tiny \
    xvfb \
    xz-utils \
    zip \
    zlib1g-dev && \
    rm -rf /var/lib/apt/lists/*

# Install pinned official Rust 1.100.1 toolchain (supports edition 2024 and all Tier-1 MSRVs up to 1.96+)
ARG RUST_VERSION=1.100.1
RUN curl -fsSL "https://static.rust-lang.org/dist/rust-${RUST_VERSION}-x86_64-unknown-linux-gnu.tar.xz" -o /tmp/rust.tar.xz && \
    mkdir -p /tmp/rust-unpack && \
    tar -xJf /tmp/rust.tar.xz --strip-components=1 -C /tmp/rust-unpack && \
    /tmp/rust-unpack/install.sh --prefix=/usr/local --without=rust-docs && \
    rm -rf /tmp/rust.tar.xz /tmp/rust-unpack && \
    rustc --version && cargo --version

WORKDIR /task
CMD ["/bin/bash"]
