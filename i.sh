#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Please run as root: sudo bash i.sh"
  exit 1
fi

# Replace with your release repo raw URL before pushing, or pass RELEASE_BASE_URL env var
RELEASE_BASE_URL="${RELEASE_BASE_URL:-https://raw.githubusercontent.com/boy-who-codes/zevarg/main}"
INSTALL_DIR="${INSTALL_DIR:-/opt/zevarg}"

for cmd in curl openssl tar gzip docker; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    if [ "$cmd" = "docker" ]; then
      echo "==> Installing Docker..."
      curl -fsSL https://get.docker.com | sh
    elif command -v apt-get >/dev/null 2>&1; then
      apt-get update -qq && apt-get install -y -qq curl openssl tar gzip >/dev/null
    fi
  fi
done

read -r -s -p "Enter ZEVARG installer unlock password: " UNLOCK_PASS
echo ""
if [ -z "${UNLOCK_PASS}" ]; then
  echo "Password cannot be empty."
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

echo "==> Fetching release manifest..."
curl -fsSL "${RELEASE_BASE_URL}/bundle.manifest" -o "${TMP_DIR}/bundle.manifest"

EXPECTED_SHA="$(grep '^SHA256=' "${TMP_DIR}/bundle.manifest" | cut -d= -f2)"
PARTS="$(grep '^zevarg-bundle\.tar\.gz\.enc\.part-' "${TMP_DIR}/bundle.manifest")"

if [ -z "${PARTS}" ]; then
  echo "Invalid bundle.manifest."
  exit 1
fi

echo "==> Downloading encrypted ZEVARG prebuilt bundle..."
: > "${TMP_DIR}/zevarg-bundle.tar.gz.enc"
for part in ${PARTS}; do
  echo "    - ${part}"
  curl -fsSL "${RELEASE_BASE_URL}/${part}" >> "${TMP_DIR}/zevarg-bundle.tar.gz.enc"
done

ACTUAL_SHA="$(sha256sum "${TMP_DIR}/zevarg-bundle.tar.gz.enc" | awk '{print $1}')"
if [ -n "${EXPECTED_SHA}" ] && [ "${ACTUAL_SHA}" != "${EXPECTED_SHA}" ]; then
  echo "Checksum mismatch! Bundle download corrupted."
  exit 1
fi

echo "==> Decrypting and extracting to ${INSTALL_DIR}..."
mkdir -p "${INSTALL_DIR}"
if ! openssl enc -d -aes-256-cbc -pbkdf2 -iter 100000 -in "${TMP_DIR}/zevarg-bundle.tar.gz.enc" -pass "pass:${UNLOCK_PASS}" | tar -xf - -C "${INSTALL_DIR}"; then
  echo "Invalid password or decryption failed."
  exit 1
fi

if [ -f "${INSTALL_DIR}/prebuilt-images.tar.gz" ]; then
  echo "==> Loading prebuilt Docker images..."
  gunzip -c "${INSTALL_DIR}/prebuilt-images.tar.gz" | docker load
  rm -f "${INSTALL_DIR}/prebuilt-images.tar.gz"
fi

echo "==> Launching ZEVARG installer..."
exec bash "${INSTALL_DIR}/i.sh" "$@"
