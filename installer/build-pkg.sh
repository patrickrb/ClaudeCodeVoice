#!/bin/sh
# Build dist/ClaudeCodeVoice-<version>.pkg to share. Needs the Xcode Command Line Tools.
# Optional signing: SIGN_APP="Developer ID Application: …" SIGN_PKG="Developer ID Installer: …"
set -eu
REPO="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(cat "$REPO/VERSION")"
ID=io.github.patrickrb.claudecodevoice
WORK="$(mktemp -d)"
ROOT="$WORK/root"
SUPPORT="$ROOT/Library/Application Support/ClaudeCodeVoice"
mkdir -p "$ROOT/Applications" "$SUPPORT" "$REPO/dist"

echo "==> Building the app"
"$REPO/app/build.sh" "$ROOT/Applications/Voice Controls.app" >/dev/null
if [ -n "${SIGN_APP:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_APP" "$ROOT/Applications/Voice Controls.app"
fi

echo "==> Staging the support files"
git -C "$REPO" ls-files | grep -v -e '^installer/' -e '^app/' \
  | rsync -a --files-from=- "$REPO/" "$SUPPORT/"
chmod 755 "$SUPPORT/install.sh" "$SUPPORT/uninstall.sh" "$SUPPORT/bin/tts" "$SUPPORT/hook/speak-reply.py"

echo "==> Packaging"
pkgbuild --analyze --root "$ROOT" "$WORK/components.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$WORK/components.plist"   # always /Applications
pkgbuild --root "$ROOT" --component-plist "$WORK/components.plist" --scripts "$REPO/installer/scripts" \
  --identifier "$ID" --version "$VERSION" --install-location / --ownership recommended \
  "$WORK/core.pkg" >/dev/null
sed "s/__VERSION__/$VERSION/" "$REPO/installer/distribution.xml" > "$WORK/distribution.xml"
OUT="$REPO/dist/ClaudeCodeVoice-$VERSION.pkg"
if [ -n "${SIGN_PKG:-}" ]; then
  productbuild --distribution "$WORK/distribution.xml" --resources "$REPO/installer/resources" \
    --package-path "$WORK" --sign "$SIGN_PKG" "$OUT" >/dev/null
else
  productbuild --distribution "$WORK/distribution.xml" --resources "$REPO/installer/resources" \
    --package-path "$WORK" "$OUT" >/dev/null
fi
rm -rf "$WORK"
echo "==> $OUT ($(du -h "$OUT" | cut -f1))"
