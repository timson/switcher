#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
UNIVERSAL=false

for arg in "$@"; do
    case "$arg" in
        --universal)
            UNIVERSAL=true
            ;;
        -h|--help)
            echo "Usage: $0 [--universal]"
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

RAW_VERSION="${APP_VERSION:-$(cat "${ROOT_DIR}/VERSION")}"
VERSION="${RAW_VERSION#v}"
ARCH_SUFFIX="$(uname -m)"
BUNDLE_ARGS=("release")

if [[ "${UNIVERSAL}" == "true" ]]; then
    ARCH_SUFFIX="universal"
    BUNDLE_ARGS+=("--universal")
fi

DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${ROOT_DIR}/build/Switcher.app"
BASE_NAME="Switcher-${VERSION}-macos-${ARCH_SUFFIX}"
ZIP_PATH="${DIST_DIR}/${BASE_NAME}.zip"
DMG_PATH="${DIST_DIR}/${BASE_NAME}.dmg"
CHECKSUM_PATH="${DIST_DIR}/SHA256SUMS.txt"

echo "==> Building Switcher.app (${VERSION}, ${ARCH_SUFFIX})..."
APP_VERSION="${VERSION}" "${ROOT_DIR}/scripts/bundle-app.sh" "${BUNDLE_ARGS[@]}"

mkdir -p "${DIST_DIR}"
rm -f "${ZIP_PATH}" "${DMG_PATH}" "${CHECKSUM_PATH}"

echo "==> Creating ZIP archive: ${ZIP_PATH}..."
ditto -c -k --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"

# Optional Apple Notarization when Developer ID + notarytool credentials are configured.
if [[ -n "${APPLE_NOTARY_APPLE_ID:-}" && -n "${APPLE_NOTARY_TEAM_ID:-}" && -n "${APPLE_NOTARY_PASSWORD:-}" ]]; then
    echo "==> Submitting ${ZIP_PATH} to Apple notarytool..."
    xcrun notarytool submit "${ZIP_PATH}" \
        --apple-id "${APPLE_NOTARY_APPLE_ID}" \
        --team-id "${APPLE_NOTARY_TEAM_ID}" \
        --password "${APPLE_NOTARY_PASSWORD}" \
        --wait

    echo "==> Stapling notarization ticket to ${APP_BUNDLE}..."
    xcrun stapler staple "${APP_BUNDLE}"
    rm -f "${ZIP_PATH}"
    ditto -c -k --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"
fi

echo "==> Creating DMG image: ${DMG_PATH}..."
STAGING_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGING_DIR}"' EXIT
cp -R "${APP_BUNDLE}" "${STAGING_DIR}/Switcher.app"
ln -s /Applications "${STAGING_DIR}/Applications"

hdiutil create \
    -volname "Switcher ${VERSION}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"

if [[ -n "${APPLE_NOTARY_APPLE_ID:-}" && -n "${APPLE_NOTARY_TEAM_ID:-}" && -n "${APPLE_NOTARY_PASSWORD:-}" ]]; then
    echo "==> Submitting ${DMG_PATH} to Apple notarytool..."
    xcrun notarytool submit "${DMG_PATH}" \
        --apple-id "${APPLE_NOTARY_APPLE_ID}" \
        --team-id "${APPLE_NOTARY_TEAM_ID}" \
        --password "${APPLE_NOTARY_PASSWORD}" \
        --wait
    xcrun stapler staple "${DMG_PATH}"
fi

echo "==> Generating SHA-256 checksums..."
(
    cd "${DIST_DIR}"
    shasum -a 256 "$(basename "${ZIP_PATH}")" "$(basename "${DMG_PATH}")" > "$(basename "${CHECKSUM_PATH}")"
    shasum -a 256 -c "$(basename "${CHECKSUM_PATH}")"
)

echo "==> Release artifacts ready in ${DIST_DIR}:"
ls -lh "${ZIP_PATH}" "${DMG_PATH}" "${CHECKSUM_PATH}"
cat "${CHECKSUM_PATH}"
