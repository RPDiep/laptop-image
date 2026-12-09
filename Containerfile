# Laptop image: Fedora Kinoite + niri + noctalia, KWallet-only secrets, LUKS TPM2+PIN.
# Built by GitHub Actions (.github/workflows/build.yml), pushed to ghcr.io/rpdiep/laptop-image.
ARG FEDORA_VERSION=45
FROM quay.io/fedora/fedora-kinoite:${FEDORA_VERSION}

COPY system_files/ /
COPY build_files/ /tmp/build/

RUN --mount=type=cache,dst=/var/cache/libdnf5 \
    bash /tmp/build/build.sh

RUN bootc container lint
