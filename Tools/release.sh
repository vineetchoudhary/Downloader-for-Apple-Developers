#!/bin/bash
# Makes a Downloader for Mac that opens on other Macs: built for release, signed with a
# Developer ID certificate, and notarized by Apple.
#
#   Tools/release.sh "Developer ID Application: Name (TEAM)" profile
#   Tools/release.sh "Developer ID Application: Name (TEAM)"     signs, but doesn't notarize
#   Tools/release.sh -                                           a trial run, only good for this Mac
#
# The certificate can also be given by its SHA-1 hash. "profile" is the name of notarization
# credentials in your Keychain. To add them once:
#   xcrun notarytool store-credentials profile
#
# Before a new version: raise MARKETING_VERSION and CURRENT_PROJECT_VERSION in the project, and write what
# is new in releases/<version>.md. That text is for the GitHub release and for the update window of the app.
#
# The result goes to build/release: the app in a zip, its debug symbols in another one, and appcast.xml, the
# signed list of versions that installed copies look at. They only accept one signed with the key "Downloader
# for Mac" in your Keychain.
# The script also writes the version and its checksum into the Homebrew cask in Casks.
set -euo pipefail

fail() { echo "release: $*" >&2; exit 1; }

identity=${1:-}
profile=${2:-}
[ -n "$identity" ] || fail "say which certificate to sign with; the top of this file explains how"

if [ "$identity" != - ]; then
  matches=$(security find-identity -v -p codesigning | grep -F -e "$identity" | grep -c "Developer ID Application" || true)
  [ "$matches" = 1 ] || fail "$matches valid Developer ID Application certificates match \"$identity\", instead of one"
fi

root=$(cd "$(dirname "$0")/.." && pwd)
out=$root/build/release
name="Downloader for Mac"
app=$out/$name.app
repository=https://github.com/vineetchoudhary/Downloader-for-Mac
version=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' "$root/App/Downloader.xcodeproj/project.pbxproj" | sort -u)
notes=$root/releases/$version.md
[ -z "$profile" ] || [ -f "$notes" ] || fail "write what is new in version $version in $notes first"
# Its tag stands for what is in the repository, so nothing else may be in a release.
[ -z "$profile" ] || [ -z "$(git -C "$root" status --porcelain 2>/dev/null)" ] || fail "commit everything first, or build in a fresh clone"
if pgrep -f "$out/.*/Contents/MacOS/" >/dev/null; then fail "quit the copy of the app that is running from $out first"; fi
rm -rf "$out"
mkdir -p "$out"

"$root/Tools/build-aria2.sh"
echo "Building $name"
# Built outside the repository, because the debug symbols are published too, and contain the paths of all files.
# This keeps the name of your home folder out of them.
work=$(mktemp -d /tmp/release.XXXXXX)
trap 'rm -rf "$work"' EXIT
mkdir "$work/build"
rsync -a --exclude .build "$root/App" "$root/Packages" "$root/Tools" "$work/"
rsync -a --exclude downloads "$root/build/aria2" "$work/build/"
xcodebuild -project "$work/App/Downloader.xcodeproj" -scheme Downloader -configuration Release \
  -destination generic/platform=macOS -derivedDataPath "$work/DerivedData" \
  ARCHS=arm64 CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build >"$out/build.log" 2>&1 ||
  { grep error: "$out/build.log" >&2 || true; fail "the build failed; the full log is $out/build.log"; }
products=$work/DerivedData/Build/Products/Release
ditto "$products/$name.app" "$app"
# Every release needs its own: they turn crash reports into readable ones.
ditto "$products/$name.app.dSYM" "$out/$name.app.dSYM"
# Takes out debugging data, including the paths of files on this Mac.
strip -S -T -x "$app/Contents/MacOS/$name" 2>/dev/null || fail "could not strip the program"
[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$version" ] || fail "the app has another version than $version"
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
sparkle=$app/Contents/Frameworks/Sparkle.framework
# Only an app in the sandbox needs these, and it can't run a helper like aria2.
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"

echo "Signing $name $version"
timestamp=--timestamp
[ "$identity" = - ] && timestamp=--timestamp=none
sign() { codesign --force --options runtime "$timestamp" --sign "$identity" "$@"; }
# From the inside out, because each signature covers what is inside.
sign "$sparkle/Versions/B/Autoupdate"
sign "$sparkle/Versions/B/Updater.app"
sign "$sparkle"
sign --identifier "$bundle.aria2c" "$app/Contents/Helpers/aria2c"
# Without these, macOS wouldn't even ask whether the app may shut down the Mac.
allowed=$(mktemp -t release)
cp "$root/App/Downloader.entitlements" "$allowed"
if [ "$identity" = - ]; then
  # Without a certificate nothing shows that Sparkle belongs to the app, and macOS would refuse to load it.
  plutil -insert 'com\.apple\.security\.cs\.disable-library-validation' -bool true "$allowed"
fi
sign --entitlements "$allowed" "$app"
rm "$allowed"
[[ $(codesign -d --entitlements - "$app" 2>&1) == *automation.apple-events* ]] || fail "the app can't ask to shut down the Mac"

# Apple would refuse any of these, but only after an upload.
codesign --verify --deep --strict "$app"
for code in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$app/Contents/Helpers/aria2c" "$app"; do
  signature=$(codesign -dv --entitlements - "$code" 2>&1)
  [[ $signature == *"flags="*"runtime"* ]] || fail "$code lacks the hardened runtime"
  [[ $signature != *get-task-allow* ]] || fail "$code can still be debugged"
  [ "$identity" = - ] && continue
  # Certificates from Apple's first Developer ID authority all stop working on 1 February 2027. G2 replaces it.
  certificate=$(mktemp -d)
  (cd "$certificate" && codesign -d --extract-certificates "$code" 2>/dev/null)
  issuer=$(openssl x509 -inform der -in "$certificate/codesign0" -noout -issuer)
  rm -rf "$certificate"
  [[ $issuer == *"Developer ID Certification Authority"* && $issuer == *G2* ]] || fail "$code isn't signed with a G2 certificate: $issuer"
  [[ $(codesign -dvv "$code" 2>&1) == *"Timestamp="* ]] || fail "$code has no secure timestamp"
done
for program in "$app/Contents/Helpers/aria2c" "$app/Contents/MacOS/$name" "$out/$name.app.dSYM/Contents/Resources/DWARF/$name"; do
  [ "$(lipo -archs "$program")" = arm64 ] || fail "$program isn't built for Apple silicon alone"
  if [ "$(strings -a "$program" | grep -c "$HOME")" != 0 ]; then fail "$program contains paths from this Mac"; fi
done

if [ "$identity" = - ]; then
  echo "Trial run finished: $app"
  exit 0
fi
if [ -z "$profile" ]; then
  echo "Signed, but not notarized, so other Macs will still refuse it: $app"
  exit 0
fi

echo "Notarizing, which usually takes a few minutes"
ditto -c -k --keepParent "$app" "$out/upload.zip"
xcrun notarytool submit "$out/upload.zip" --keychain-profile "$profile" --wait 2>&1 | tee "$out/notary.log" || true
rm "$out/upload.zip"
if ! grep -q 'status: Accepted' "$out/notary.log"; then
  id=$(awk '/id:/ {print $2; exit}' "$out/notary.log")
  [ -z "$id" ] || xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || true
  fail "Apple did not accept it"
fi
xcrun stapler staple --quiet "$app"
verdict=$(spctl --assess --type execute --verbose "$app" 2>&1) || fail "macOS refuses it: $verdict"
[[ $verdict == *"Notarized Developer ID"* ]] || fail "macOS doesn't see it as notarized: $verdict"

archive=${name// /-}-$version.zip
mkdir "$out/feed"
# Without the extra attributes that files have on this Mac. Some tools unpack them as files inside the app,
# and macOS then calls it damaged.
ditto -c -k --norsrc --noextattr --keepParent "$app" "$out/feed/$archive"
unzip -q "$out/feed/$archive" -d "$out/unpacked"
codesign --verify --deep --strict "$out/unpacked/$name.app" || fail "the app is damaged after unpacking $archive"
rm -r "$out/unpacked"
cp "$notes" "$out/feed/${archive%.zip}.md"
"$work/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast" --account "$name" \
  --embed-release-notes --maximum-deltas 0 --link "$repository" \
  --download-url-prefix "$repository/releases/download/$version/" -o "$out/appcast.xml" "$out/feed"
grep -q "sparkle:edSignature" "$out/appcast.xml" || fail "the list of versions isn't signed"
mv "$out/feed/$archive" "$out/$archive"
rm -r "$out/feed"
symbols=${archive%.zip}.dSYM.zip
ditto -c -k --norsrc --noextattr --keepParent "$out/$name.app.dSYM" "$out/$symbols"
checksum=$(shasum -a 256 "$out/$archive" | cut -d' ' -f1)
cask=$root/Casks/downloader-for-mac.rb
sed -i '' -e "s/^  version .*/  version \"$version\"/" -e "s/^  sha256 .*/  sha256 \"$checksum\"/" "$cask"
grep -q "$checksum" "$cask" || fail "the checksum isn't in $cask"
echo "Ready to publish: $out/$archive, $symbols and appcast.xml"
echo "$checksum  $archive"
echo "To publish it. The main branch comes last, because the website is made from it:"
echo "  git tag $version && git push origin $version"
echo "  gh release create $version --verify-tag --title '$name $version' --notes-file 'releases/$version.md' 'build/release/$archive' build/release/appcast.xml 'build/release/$symbols#Debug symbols (only for reading crash reports)'"
echo "  git push origin master"
echo "Then commit and push Casks/downloader-for-mac.rb, so that Homebrew installs this version."
