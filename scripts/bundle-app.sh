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

RAW_VERSION="${APP_VERSION:-$(cat "${ROOT_DIR}/VERSION" 2>/dev/null || echo "0.4.0")}"
APP_SHORT_VERSION="${RAW_VERSION#v}"
BUILD_NUMBER="${APP_BUILD_NUMBER:-$(date +%Y%m%d%H)}"

cd "${ROOT_DIR}"
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}"

if [[ "${UNIVERSAL}" == "true" ]]; then
    echo "==> Building ${APP_NAME} (${CONFIG}, Universal: arm64 + x86_64)..."
    swift build -c "${CONFIG}" --arch arm64
    swift build -c "${CONFIG}" --arch x86_64

    ARM_BIN="$(swift build -c "${CONFIG}" --arch arm64 --show-bin-path)/${APP_NAME}"
    X86_BIN="$(swift build -c "${CONFIG}" --arch x86_64 --show-bin-path)/${APP_NAME}"

    if [[ ! -f "${ARM_BIN}" || ! -f "${X86_BIN}" ]]; then
        echo "Error: Universal binaries not found at ${ARM_BIN} / ${X86_BIN}" >&2
        exit 1
    fi

    echo "==> Creating universal Mach-O binary via lipo..."
    lipo -create -output "${MACOS_DIR}/${APP_NAME}" "${ARM_BIN}" "${X86_BIN}"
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

echo "==> Done! Launch with:"
echo "    open \"${APP_BUNDLE}\""
