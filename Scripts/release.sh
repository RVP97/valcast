#!/bin/bash
# Build, sign, notarize, publish a GitHub Release, and bump the Homebrew tap from your Mac.
# Usage: ./Scripts/release.sh <version> [stable|beta] [--skip-cloudkit-check] [--skip-publish]
set -euo pipefail

cd "$(dirname "$0")/.." || exit 1

if [ $# -lt 1 ]; then
    echo "Usage: ./Scripts/release.sh <version> [stable|beta] [--skip-cloudkit-check] [--skip-publish]" >&2
    exit 1
fi

BASE_VERSION="$1"
shift

CHANNEL="stable"
SKIP_CLOUDKIT=0
SKIP_PUBLISH=0

while [ $# -gt 0 ]; do
    case "$1" in
        stable|beta) CHANNEL="$1" ;;
        --skip-cloudkit-check) SKIP_CLOUDKIT=1 ;;
        --skip-publish) SKIP_PUBLISH=1 ;;
        *) echo "✗ Unknown argument: $1" >&2; exit 1 ;;
    esac
    shift
done

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
export REPO="${REPO:-RVP97/valcast}"
TAP_REPO="${TAP_REPO:-RVP97/homebrew-valcast}"
export APPLE_TEAM_ID="${APPLE_TEAM_ID:-JWDA82S3B5}"
export SIGNING_IDENTITY="${SIGNING_IDENTITY:-Developer ID Application: Rodrigo Valle Pinto (${APPLE_TEAM_ID})}"
export NOTARY_KEYCHAIN_PROFILE="${NOTARY_KEYCHAIN_PROFILE:-valcast-notary}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

case "$CHANNEL" in
    stable)
        FULL_VERSION="$BASE_VERSION"
        DISPLAY_NAME="Valcast"
        BUNDLE_ID="com.rovapin.valcast"
        URL_SCHEME="valcast"
        PROFILE="Valcast Developer ID"
        CASK="valcast"
        PRERELEASE=false
        ;;
    beta)
        FULL_VERSION="${BASE_VERSION}-beta.${BUILD_NUMBER}"
        DISPLAY_NAME="Valcast Beta"
        BUNDLE_ID="com.rovapin.valcast.beta"
        URL_SCHEME="valcast-beta"
        PROFILE="Valcast Beta Developer ID"
        CASK="valcast@beta"
        PRERELEASE=true
        ;;
esac

TAG="v${FULL_VERSION}"
DMG_FILE="Valcast-${FULL_VERSION}.dmg"
ZIP_FILE="Valcast-${FULL_VERSION}.zip"
UNIVERSAL_DMG_FILE="Valcast-Universal-${FULL_VERSION}.dmg"
UNIVERSAL_ZIP_FILE="Valcast-Universal-${FULL_VERSION}.zip"
PROFILE_FILE="Config/Profiles/${PROFILE// /_}.provisionprofile"

echo "▸ Valcast release ${FULL_VERSION} (${CHANNEL})"

if ! security find-identity -v -p codesigning | grep -Fq "$SIGNING_IDENTITY"; then
    echo "✗ Missing signing identity: ${SIGNING_IDENTITY}" >&2
    echo "  Create a 'Developer ID Application' certificate in Xcode → Settings → Accounts → Manage Certificates." >&2
    exit 1
fi

if [ -f "$PROFILE_FILE" ]; then
    ./Scripts/install-provisioning-profile.sh "$PROFILE_FILE"
else
    INSTALLED_DIR="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
    FOUND_PROFILE=0
    if [ -d "$INSTALLED_DIR" ]; then
        for f in "$INSTALLED_DIR"/*.provisionprofile; do
            [ -f "$f" ] || continue
            if [ "$(security cms -D -i "$f" 2>/dev/null | plutil -extract Name raw -o - - 2>/dev/null || true)" = "$PROFILE" ]; then
                FOUND_PROFILE=1
                break
            fi
        done
    fi
    if [ "$FOUND_PROFILE" -eq 0 ]; then
        echo "✗ Provisioning profile '${PROFILE}' not found in ${PROFILE_FILE} or Xcode profiles." >&2
        echo "  Create a Developer ID profile for ${BUNDLE_ID} (with iCloud/CloudKit + Push) and save it to ${PROFILE_FILE}." >&2
        exit 1
    fi
fi

if [ -z "${UPDATE_SIGNING_KEY:-}" ]; then
    UPDATE_SIGNING_KEY="$(security find-generic-password -s "com.rovapin.valcast.update-signing-key" -a "release" -w 2>/dev/null || true)"
    export UPDATE_SIGNING_KEY
fi
if [ -z "${UPDATE_SIGNING_KEY:-}" ]; then
    echo "✗ UPDATE_SIGNING_KEY not set and not found in Keychain (service: com.rovapin.valcast.update-signing-key)." >&2
    exit 1
fi
if [ -z "${UPDATE_SIGNING_PQ_KEY:-}" ]; then
    UPDATE_SIGNING_PQ_KEY="$(security find-generic-password -s "com.rovapin.valcast.update-signing-pq-key" -a "release" -w 2>/dev/null || true)"
    export UPDATE_SIGNING_PQ_KEY
fi

if [ -z "${NOTARY_KEY_P8_BASE64:-}" ]; then
    if ! xcrun notarytool history --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" >/dev/null 2>&1; then
        echo "✗ notarytool keychain profile '${NOTARY_KEYCHAIN_PROFILE}' is missing or invalid." >&2
        echo "  Store it once with:" >&2
        echo "    xcrun notarytool store-credentials ${NOTARY_KEYCHAIN_PROFILE} --key ~/path/AuthKey_<ID>.p8 --key-id <KEY_ID> --issuer <ISSUER_ID>" >&2
        exit 1
    fi
fi

./Scripts/check-migrations.sh

if [ "$SKIP_CLOUDKIT" -eq 0 ]; then
    ./Scripts/check-cloudkit-schema.sh "iCloud.${BUNDLE_ID}"
fi

if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
DIST="dist"
rm -rf "$DIST"
mkdir -p "$DIST"

build_app() {
    local ARCHS="$1" DERIVED="$2"
    echo "▸ Building ${DISPLAY_NAME}.app (${FULL_VERSION}, ${ARCHS})…"
    xcodebuild -project Valcast.xcodeproj -scheme Valcast -configuration Release \
        -derivedDataPath "$DERIVED" \
        ARCHS="$ARCHS" ONLY_ACTIVE_ARCH=NO \
        CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGNING_IDENTITY" DEVELOPMENT_TEAM="$APPLE_TEAM_ID" \
        OTHER_CODE_SIGN_FLAGS="--timestamp" \
        PRODUCT_NAME="$DISPLAY_NAME" VALCAST_BUNDLE_IDENTIFIER="$BUNDLE_ID" \
        VALCAST_URL_SCHEME="$URL_SCHEME" \
        VALCAST_ENTITLEMENTS=Valcast/ValcastCloud.entitlements VALCAST_PROVISIONING_PROFILE="$PROFILE" \
        MARKETING_VERSION="$FULL_VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
        build
}

build_app arm64 "$WORK/DerivedData"
APP="$WORK/DerivedData/Build/Products/Release/${DISPLAY_NAME}.app"
./Scripts/check-archs.sh "$APP" arm64
./Scripts/verify-signature.sh "$APP"
./Scripts/check-update-path.sh "$APP" "$CHANNEL"
./Scripts/package-release.sh "$APP" "${DIST}/${DMG_FILE}" "${DIST}/${ZIP_FILE}"

UPLOAD_FILES=("${DIST}/${DMG_FILE}" "${DIST}/${ZIP_FILE}" "${DIST}/${ZIP_FILE}.sig")
if [ "$CHANNEL" = "stable" ]; then
    cp "${DIST}/${DMG_FILE}" "${DIST}/Valcast.dmg"
    UPLOAD_FILES+=("${DIST}/Valcast.dmg")
fi

# macOS 26 is the last release to boot on Intel, so stable also ships a universal build.
UNIVERSAL_FILES=()
if [ "$CHANNEL" = "stable" ]; then
    build_app "arm64 x86_64" "$WORK/DerivedData-Universal"
    UNIVERSAL_APP="$WORK/DerivedData-Universal/Build/Products/Release/${DISPLAY_NAME}.app"
    ./Scripts/check-archs.sh "$UNIVERSAL_APP" arm64 x86_64
    ./Scripts/verify-signature.sh "$UNIVERSAL_APP"
    ./Scripts/package-release.sh "$UNIVERSAL_APP" \
        "${DIST}/${UNIVERSAL_DMG_FILE}" "${DIST}/${UNIVERSAL_ZIP_FILE}"
    UNIVERSAL_FILES=("${DIST}/${UNIVERSAL_DMG_FILE}" "${DIST}/${UNIVERSAL_ZIP_FILE}" \
        "${DIST}/${UNIVERSAL_ZIP_FILE}.sig")
fi

echo "✓ Packaged release artifacts in ${DIST}/"
ls -lh "$DIST"

if [ "$SKIP_PUBLISH" -eq 1 ]; then
    echo "▸ --skip-publish set; skipping GitHub Release and Homebrew tap update."
    exit 0
fi

REPO="$REPO" CHANNEL="$CHANNEL" TAG="$TAG" VERSION="$FULL_VERSION" \
    DISPLAY_NAME="$DISPLAY_NAME" BUNDLE_ID="$BUNDLE_ID" CASK="rvp97/valcast/${CASK}" \
    ./Scripts/release-notes.sh "$WORK/notes.md" "$WORK/changelog.md"

PRERELEASE_FLAG=""
if [ "$PRERELEASE" = "true" ]; then
    PRERELEASE_FLAG="--prerelease"
fi

echo "▸ Publishing GitHub Release ${TAG} on ${REPO}…"
gh release create "$TAG" "${UPLOAD_FILES[@]}" \
    --repo "$REPO" \
    --title "${DISPLAY_NAME} ${FULL_VERSION}" \
    --notes-file "$WORK/notes.md" \
    $PRERELEASE_FLAG

# Attached second, so clients predating arch-aware selection still take the thin zip first.
if [ ${#UNIVERSAL_FILES[@]} -gt 0 ]; then
    echo "▸ Attaching the universal build to ${TAG}…"
    gh release upload "$TAG" "${UNIVERSAL_FILES[@]}" --repo "$REPO"
fi

echo "▸ Updating Homebrew cask ${CASK} in ${TAP_REPO}…"
SHA="$(shasum -a 256 "${DIST}/${DMG_FILE}" | awk '{print $1}')"
TAP_DIR="$WORK/tap"
gh repo clone "$TAP_REPO" "$TAP_DIR" -- --depth 1
CASK_FILE="$TAP_DIR/Casks/${CASK}.rb"
if [ ! -f "$CASK_FILE" ]; then
    echo "✗ ${CASK_FILE} not found in ${TAP_REPO}." >&2
    exit 1
fi
sed -i '' -E "s|^  version \".*\"|  version \"${FULL_VERSION}\"|" "$CASK_FILE"
sed -i '' -E "s|^  sha256 .*|  sha256 \"${SHA}\"|" "$CASK_FILE"
(
    cd "$TAP_DIR"
    git add "Casks/${CASK}.rb"
    if git diff --cached --quiet; then
        echo "No cask changes to commit."
    else
        git commit -m "${CASK} ${FULL_VERSION}"
        git push
    fi
)

if [ "$CHANNEL" = "stable" ]; then
    echo "▸ Rebuilding the website…"
    gh workflow run website.yml --repo "$REPO" --ref main
fi

echo "✓ Released ${DISPLAY_NAME} ${FULL_VERSION}"
echo "  GitHub:   https://github.com/${REPO}/releases/tag/${TAG}"
echo "  Download: https://valcast.vallepinto.com/download"
echo "  Homebrew: brew install --cask rvp97/valcast/${CASK}"
