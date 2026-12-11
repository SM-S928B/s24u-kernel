ARG BASE_IMAGE
FROM ${BASE_IMAGE}

ARG UBUNTU_SNAPSHOT
RUN test -n "$UBUNTU_SNAPSHOT" \
    && sed -i "s|^URIs: .*|URIs: https://snapshot.ubuntu.com/ubuntu/${UBUNTU_SNAPSHOT}/|" /etc/apt/sources.list.d/ubuntu.sources \
    && apt-get -o Acquire::https::CaInfo=/run/ubuntu-snapshot-ca.pem update \
    && DEBIAN_FRONTEND=noninteractive apt-get -o Acquire::https::CaInfo=/run/ubuntu-snapshot-ca.pem \
        install -y --no-install-recommends \
        bc bison build-essential ca-certificates ccache cpio curl file flex git kmod \
        libelf-dev libssl-dev lz4 openssl python-is-python3 python3 rsync unzip xz-utils zip zstd \
    && rm -rf /var/lib/apt/lists/* /var/log/apt/* /var/log/dpkg.log
