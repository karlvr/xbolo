#!/usr/bin/env bash
# Build the distributable XBolo app and its .dmg.
#
#   scripts/package.sh                signed, notarized and stapled app and .dmg
#   scripts/package.sh --no-notarize  signed app and .dmg that are not notarized,
#                                     for a local check
#   scripts/package.sh --app-only     the signed app only
#
# Each build archives the Release app, then exports it with the Developer ID
# Application certificate of XK72 Limited in the keychain. The output is in
# build/.
#
# The version and the build number come from the git tags
# (scripts/build-tags.sh). A release needs a release tag, a working tree with
# no changes and .env.notarize (copy .env.notarize.example). It notarizes and
# staples the app, then makes the .dmg, signs it, notarizes it and staples it.
# Then it tags HEAD as builds/<number>. It does not push the tag. The other two
# builds do not need these things and do not tag. With no release tag, they
# use the version 0.0.0.
#
# dmgbuild (from mise) makes the .dmg from scripts/dmg/settings.py: the app
# and a link to Applications over a background with an arrow
# (scripts/dmg/make-background.swift draws it).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/XBolo.xcodeproj"
TEAM_ID="9A5PCU4FSD"
BUILD="$ROOT/build"
ARCHIVE="$BUILD/XBolo.xcarchive"
EXPORT="$BUILD/export"
APP="$EXPORT/XBolo.app"
ENV_FILE="$ROOT/.env.notarize"

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# What to make: release, dmg or app.
MODE=release
case "${1:-}" in
  "") ;;
  --no-notarize) MODE=dmg ;;
  --app-only) MODE=app ;;
  *) die "unknown argument $1. Use --no-notarize, --app-only or no argument." ;;
esac

# shellcheck source=build-tags.sh
source "$ROOT/scripts/build-tags.sh"

log "Choosing the version and the build number"
if [[ $MODE == release ]]; then
  require_clean_tree
fi
choose_version
if [[ -z "$VERSION" ]]; then
  [[ $MODE != release ]] ||
    die "HEAD contains no release tag. Make one, for example: git tag releases/1.0"
  VERSION=0.0.0
  echo "HEAD contains no release tag, so the build has the version $VERSION."
else
  echo "The version is $VERSION, from the tag releases/$VERSION."
fi
choose_build_number

# Check these before the build, which takes some minutes.
for file in "Third-party/TCMPortMapper/Port Map.xcodeproj/project.pbxproj" \
  Third-party/TCMPortMapper/framework/libnatpmp/natpmp.h \
  Third-party/TCMPortMapper/framework/miniupnp/miniupnpc; do
  [[ -e "$ROOT/$file" ]] || die "$file is missing. Run: git submodule update --init --recursive"
done

if [[ $MODE != app ]]; then
  # awk reads all the lines, because an early exit would break the pipe.
  IDENTITY="$(security find-identity -v -p codesigning |
    awk -v team="($TEAM_ID)" '!found && /Developer ID Application:/ && index($0, team) { print $2; found = 1 }')"
  [[ -n "$IDENTITY" ]] || die "the keychain has no Developer ID Application certificate for team $TEAM_ID"
fi

if [[ $MODE == release ]]; then
  [[ -f "$ENV_FILE" ]] || die "$ENV_FILE not found. Copy .env.notarize.example and fill it in, or pass --no-notarize."
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
  [[ -f "${APPLE_API_KEY_PATH:-}" && -n "${APPLE_API_KEY:-}" && -n "${APPLE_API_ISSUER:-}" ]] ||
    die "$ENV_FILE does not give a key ID, an issuer ID and the path of a key file."
  NOTARY=(--key "$APPLE_API_KEY_PATH" --key-id "$APPLE_API_KEY" --issuer "$APPLE_API_ISSUER")
fi

log "Making the Xcode project"
(cd "$ROOT" && mise run --quiet app:project)

rm -rf "$BUILD"
mkdir -p "$BUILD"

log "Archiving"
xcodebuild -project "$PROJECT" -scheme "Mac OS X" -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$BUILD/DerivedData" \
  -archivePath "$ARCHIVE" -xcconfig "$ROOT/scripts/archive.xcconfig" \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" archive -quiet
if [[ "$(ls "$ARCHIVE/Products")" != Applications ]]; then
  (cd "$ARCHIVE/Products" && find . -type f -not -path './Applications/*') >&2
  die "the archive installs the files above in addition to the app, so Xcode cannot export it. Set SKIP_INSTALL for their targets in project.yml."
fi

log "Exporting with Developer ID"
cat >"$BUILD/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
EOF
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
  -exportOptionsPlist "$BUILD/ExportOptions.plist" -quiet

log "Checking the app"
info() { /usr/libexec/PlistBuddy -c "Print $1" "$APP/Contents/Info.plist"; }
[[ "$(info CFBundleShortVersionString)" == "$VERSION" ]] ||
  die "the app has the version $(info CFBundleShortVersionString), not $VERSION"
[[ "$(info CFBundleVersion)" == "$BUILD_NUMBER" ]] ||
  die "the app has the build number $(info CFBundleVersion), not $BUILD_NUMBER"
codesign --verify --strict --deep "$APP"

# Each binary in the app, in any folder, must have the Developer ID signature
# of the team and a secure timestamp. Apple notarizes an executable only when
# it also has the hardened runtime.
while IFS= read -r -d '' code; do
  # Capture each output first: `grep -q` exits at the first match, and under
  # pipefail the writer's broken pipe would count as a failure.
  kind="$(file -b "$code")"
  grep -q '^Mach-O' <<<"$kind" || continue
  signature="$(codesign -dvv "$code" 2>&1)"
  grep -q "^TeamIdentifier=$TEAM_ID\$" <<<"$signature" || die "$code is not signed by team $TEAM_ID"
  grep -q '^Authority=Developer ID Application:' <<<"$signature" || die "$code does not have a Developer ID signature"
  grep -q '^Timestamp=' <<<"$signature" || die "$code does not have a secure timestamp"
  if grep -q 'executable' <<<"$kind"; then
    grep -q 'flags=.*runtime' <<<"$signature" || die "$code does not have the hardened runtime"
  fi
done < <(find "$APP" -type f -print0)

if [[ $MODE == release ]]; then
  log "Notarizing the app"
  ditto -c -k --keepParent "$APP" "$BUILD/XBolo.zip"
  xcrun notarytool submit "$BUILD/XBolo.zip" "${NOTARY[@]}" --wait
  xcrun stapler staple "$APP"
  rm "$BUILD/XBolo.zip"
fi

if [[ $MODE != app ]]; then
  log "Making the disk image"
  DMG="$BUILD/XBolo-$VERSION.dmg"
  # The settings file names the background relative to the repository root.
  (cd "$ROOT" && mise exec -- dmgbuild -s scripts/dmg/settings.py -D app="$APP" XBolo "$DMG")

  log "Signing the disk image"
  codesign --sign "$IDENTITY" --timestamp "$DMG"
fi

if [[ $MODE == release ]]; then
  log "Notarizing the disk image"
  xcrun notarytool submit "$DMG" "${NOTARY[@]}" --wait
  xcrun stapler staple "$DMG"
  spctl -a -vv -t exec "$APP"
  spctl -a -vv -t open --context context:primary-signature "$DMG"

  log "Tagging the release"
  tag_build "$BUILD_NUMBER" "$VERSION"
fi

echo
echo "Version: $VERSION ($BUILD_NUMBER)"
echo "App: $APP"
if [[ $MODE != app ]]; then
  echo "DMG: $DMG"
fi
if [[ $MODE == dmg ]]; then
  echo "The disk image is not notarized. Do not give it to other people."
fi
if [[ $MODE == release ]]; then
  echo "Push the tags of this release: git push <remote> releases/$VERSION builds/$BUILD_NUMBER"
fi
