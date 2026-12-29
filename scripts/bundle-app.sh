#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="debug"
UNIVERSAL=false

for arg in "$@"; do
    case "$arg" in
        debug|release)
            CONFIG="$arg"
            ;;
        --universal)
            UNIVERSAL=true
            ;;
        -h|--help)
            echo "Usage: $0 [debug|release] [--universal]"
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 1
            ;;
    esac
done

APP_NAME="Switcher"
BUNDLE_ID="com.switcher.app"
APP_BUNDLE="${ROOT_DIR}/build/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ICON_PNG="${ROOT_DIR}/assets/AppIcon-1024.png"
ICON_ICNS="${RESOURCES_DIR}/AppIcon.icns"

RAW_VERSION="${APP_VERSION:-$(cat "${ROOT_DIR}/VERSION")}"
APP_SHORT_VERSION="${RAW_VERSION#v}"
if [[ ! "$APP_SHORT_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Expected a numeric X.Y.Z version." >&2
    exit 1
fi
BUILD_NUMBER="${APP_BUILD_NUMBER:-$(date +%Y%m%d%H)}"

cd "${ROOT_DIR}"
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

if [[ "${UNIVERSAL}" == "true" ]]; then
    echo "==> Building ${APP_NAME} (${CONFIG}, Universal: arm64 + x86_64)..."
    # SwiftPM's Xcode build system can use the same product path for both
    # architectures. Preserve each slice before starting the next build.
    SLICES="$(mktemp -d)"
    trap 'rm -rf "${SLICES}"' EXIT
    for ARCH in arm64 x86_64; do
        swift build -c "${CONFIG}" --arch "${ARCH}"
        BIN_PATH="$(swift build -c "${CONFIG}" --arch "${ARCH}" --show-bin-path)/${APP_NAME}"
        lipo "${BIN_PATH}" -verify_arch "${ARCH}"
        cp "${BIN_PATH}" "${SLICES}/${ARCH}"
    done

    echo "==> Creating universal Mach-O binary via lipo..."
    lipo -create -output "${MACOS_DIR}/${APP_NAME}" "${SLICES}/arm64" "${SLICES}/x86_64"
    for ARCH in arm64 x86_64; do
        lipo "${MACOS_DIR}/${APP_NAME}" -verify_arch "${ARCH}"
    done
else
    echo "==> Building ${APP_NAME} (${CONFIG})..."
    swift build -c "${CONFIG}"

    BIN_PATH="$(swift build -c "${CONFIG}" --show-bin-path)/${APP_NAME}"
    if [[ ! -f "${BIN_PATH}" ]]; then
        echo "Error: Built binary not found at ${BIN_PATH}" >&2
        exit 1
    fi
    cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
fi

chmod +x "${MACOS_DIR}/${APP_NAME}"

# Generate multi-resolution macOS AppIcon.icns from assets/AppIcon-1024.png if present.
ICON_PLIST_ENTRY=""
if [[ -f "${ICON_PNG}" ]]; then
    echo "==> Generating AppIcon.icns from ${ICON_PNG}..."
    ICONSET_DIR="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "${ICONSET_DIR}"
    sips -z 16 16     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_16x16.png"      >/dev/null
    sips -z 32 32     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_16x16@2x.png"   >/dev/null
    sips -z 32 32     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_32x32.png"      >/dev/null
    sips -z 64 64     "${ICON_PNG}" --out "${ICONSET_DIR}/icon_32x32@2x.png"   >/dev/null
    sips -z 128 128   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_128x128.png"    >/dev/null
    sips -z 256 256   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_128x128@2x.png" >/dev/null
    sips -z 256 256   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_256x256.png"    >/dev/null
    sips -z 512 512   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_256x256@2x.png" >/dev/null
    sips -z 512 512   "${ICON_PNG}" --out "${ICONSET_DIR}/icon_512x512.png"    >/dev/null
    sips -z 1024 1024 "${ICON_PNG}" --out "${ICONSET_DIR}/icon_512x512@2x.png" >/dev/null
    iconutil -c icns "${ICONSET_DIR}" -o "${ICON_ICNS}"
    rm -rf "$(dirname "${ICONSET_DIR}")"
    ICON_PLIST_ENTRY=$'    <key>CFBundleIconFile</key>\n    <string>AppIcon</string>'
fi

echo "==> Writing Info.plist (version ${APP_SHORT_VERSION}, build ${BUILD_NUMBER})..."
cat > "${CONTENTS_DIR}/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
${ICON_PLIST_ENTRY}
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_SHORT_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

# Prefer explicit SIGNING_IDENTITY, or a local "Switcher Dev" code-signing cert (preserves
# macOS Accessibility permissions across rebuilds), falling back to ad-hoc "-" signing.
IDENTITY="${SIGNING_IDENTITY:-}"
if [[ -z "${IDENTITY}" ]]; then
    if security find-identity -v -p codesigning 2>/dev/null | grep -q '"Switcher Dev"'; then
        IDENTITY="Switcher Dev"
    else
        IDENTITY="-"
    fi
fi

if [[ "${IDENTITY}" == "-" ]]; then
    echo "==> Ad-hoc code signing ${APP_BUNDLE}..."
    codesign --force --deep --sign - "${APP_BUNDLE}"
    echo "    Note: Ad-hoc signing changes the binary CDHash on each rebuild."
    echo "    If Accessibility shows a warning after rebuilding, run:"
    echo "      tccutil reset Accessibility ${BUNDLE_ID}"
else
    echo "==> Code signing ${APP_BUNDLE} with identity '${IDENTITY}'..."
    if [[ "${IDENTITY}" == Developer\ ID* ]]; then
        codesign --force --deep --timestamp --options runtime --sign "${IDENTITY}" "${APP_BUNDLE}"
    else
        codesign --force --deep --sign "${IDENTITY}" "${APP_BUNDLE}"
    fi
fi

codesign --verify --deep --strict "${APP_BUNDLE}"
[[ "$("${MACOS_DIR}/${APP_NAME}" version)" == "Switcher ${APP_SHORT_VERSION}" ]] || {
    echo "Packaged CLI version does not match the bundle." >&2
    exit 1
}

echo "==> Done! Launch with:"
echo "    open \"${APP_BUNDLE}\""
