FROM debian:trixie

LABEL org.vulnbench.role="vm-debian-build-v1"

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
    cargo \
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
    libbrotli-dev \
    libbz2-dev \
    libcurl4-openssl-dev \
    libedit2 \
    libexpat1-dev \
    libffi-dev \
    libfreetype-dev \
    libicu-dev \
    libjpeg-dev \
    liblcms2-dev \
    libopenjp2-7-dev \
    libpcre2-dev \
    libpng-dev \
    libreadline-dev \
    libsodium-dev \
    libsqlite3-dev \
    libssl-dev \
    libtiff-dev \
    libtool \
    libuv1-dev \
    libwebp-dev \
    libxml2-dev \
    libxslt1-dev \
    maven \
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
    ripgrep \
    rustc \
    tar \
    unzip \
    util-linux \
    vim-tiny \
    xz-utils \
    zip \
    zlib1g-dev && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /task
CMD ["/bin/bash"]
