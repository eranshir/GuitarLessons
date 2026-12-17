#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mode="${1:-development}"
updater=()
if [ "$mode" = --distribution ]; then
    dest="build/distribution/Guitar Lessons.app"
    if [ -e "$dest" ]; then
        echo "Use a fresh build/distribution directory." >&2
        exit 1
    fi
    bash Release/sparkle.sh
    updater=(-F build/update/sdk -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks)
elif [ "$mode" = development ]; then
    runtime="$HOME/Library/Application Support/GuitarLessons/runtime"
    if [ ! -x "$runtime/bin/python" ]; then
        uv venv --python 3.12 "$runtime"
    fi
    uv pip install --python "$runtime/bin/python" "pyguitarpro==0.11" "numpy==2.5.5" "yt-dlp[default]==2026.12.6"
    command -v ffmpeg >/dev/null
    command -v ffprobe >/dev/null
    command -v deno >/dev/null
    dest="build/Guitar Lessons.app"
else
    echo "Usage: $0 [--distribution]" >&2
    exit 1
fi
mkdir -p "$dest/Contents/MacOS" "$dest/Contents/Resources" build/AppIcon.iconset
bundle="$dest/Contents/Resources"
cp LICENSE NOTICE Website/{privacy,terms,community}.md "$bundle/"
cp Tools/{lesson,advice,coach,youtube,rhythm,astra,usage,tab_hints,tab_library,analysis_time,passages}.py "$bundle/"
# Remove the previous edition from incremental development builds.
rm -f "$bundle/Tabs.sqlite" "$bundle/Library licenses.txt" "$dest/Contents/MacOS/TabLibrary"
(cd Tools/Catalog && npm ci --ignore-scripts --no-fund --no-audit)
parser="Tools/Catalog/node_modules/@coderline/alphatab"
mkdir -p "$bundle/Catalog"
cp Tools/Catalog/{scan,fallback}.py "$parser/dist/alphaTab.core.min.mjs" "$parser/LICENSE" "$bundle/Catalog/"
sed "s|@coderline/alphatab|./alphaTab.core.min.mjs|" Tools/Catalog/analyze.mjs > "$bundle/Catalog/analyze.mjs"
command -v node >/dev/null
guitar="${GUITAR_SF2:-../guitarStudio/GuitarStudio/Resources/guitar.sf2}"
if [ ! -r "$guitar" ]; then
    echo "Set GUITAR_SF2 to a readable guitar SoundFont (.sf2) with instrument 0." >&2
    exit 1
fi
cp "$guitar" "$bundle/guitar.sf2"
mkdir -p "$bundle/Network"
cp Network/{package.json,package-lock.json,main.js,peer.js,score.js,library.js} "$bundle/Network/"
(cd "$bundle/Network" && npm ci --omit=dev --ignore-scripts --no-bin-links --no-fund --no-audit)
# npm ships native helpers for many platforms. Keep only the current Mac's builds.
arch=$(uname -m)
if [ "$arch" = x86_64 ]; then arch=x64; fi
for dir in "$bundle"/Network/node_modules/*/prebuilds/*; do
    if [ -d "$dir" ] && [ "${dir##*/}" != "darwin-$arch" ]; then rm -rf "$dir"; fi
done
swift Tools/Icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$bundle/AppIcon.icns"
cat > "$dest/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.eranshir.GuitarLessons</string>
<key>CFBundleName</key><string>Guitar Lessons</string>
<key>CFBundleExecutable</key><string>GuitarLessons</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.18</string>
<key>CFBundleVersion</key><string>23</string>
<key>UTExportedTypeDeclarations</key>
<array><dict>
  <key>UTTypeIdentifier</key><string>com.eranshir.guitarlessons.lesson</string>
  <key>UTTypeDescription</key><string>Guitar Lesson</string>
  <key>UTTypeConformsTo</key><array><string>public.json</string></array>
  <key>UTTypeTagSpecification</key><dict>
    <key>public.filename-extension</key><array><string>glesson</string><string>glessons</string></array>
  </dict>
</dict></array>
<key>CFBundleDocumentTypes</key>
<array><dict>
  <key>CFBundleTypeName</key><string>Guitar Lesson</string>
  <key>CFBundleTypeRole</key><string>Viewer</string>
  <key>LSHandlerRank</key><string>Owner</string>
  <key>LSItemContentTypes</key><array><string>com.eranshir.guitarlessons.lesson</string></array>
  <key>CFBundleTypeIconFile</key><string>AppIcon.icns</string>
</dict></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
if [ "$mode" = --distribution ]; then
    plist="$dest/Contents/Info.plist"
    plutil -insert SUFeedURL -string 'https://guitar-lessons.studio/appcast.xml' "$plist"
    plutil -insert SUPublicEDKey -string 'MArcAsoDXcsRcJGfWrrfkC/MpingiIkUH7DdXVhX34A=' "$plist"
    plutil -insert SURequireSignedFeed -bool YES "$plist"
    plutil -insert SURequireFeedBundleIdentifier -bool YES "$plist"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$plist"
    plutil -insert SUAllowsKeyRotationBeforeExtraction -bool NO "$plist"
    plutil -insert SUAllowsPackageUpdates -bool NO "$plist"
    plutil -insert SUEnableAutomaticChecks -bool YES "$plist"
    plutil -insert SUScheduledCheckInterval -integer 86400 "$plist"
    plutil -insert SUAutomaticallyUpdate -bool NO "$plist"
    plutil -insert SUSendProfileInfo -bool NO "$plist"
    mkdir -p "$dest/Contents/Frameworks"
    ditto --noextattr --norsrc build/update/sdk/Sparkle.framework "$dest/Contents/Frameworks/Sparkle.framework"
    cp build/update/sdk/LICENSE "$bundle/Sparkle.txt"
fi
model="${BASIC_PITCH_MODEL:-../guitarStudio/GuitarStudio/Resources/Models/nmp.mlpackage}"
if [ -d "$model" ]; then
    xcrun coremlcompiler compile "$model" "$bundle"
fi
# Keep the two Mach-O deployment targets consistent with LSMinimumSystemVersion.
target="$(uname -m)-apple-macosx14.0"
swiftc -target "$target" -O Tools/Detection/*.swift -o "$bundle/pitch"
codesign --force --sign - "$bundle/pitch"
swiftc -target "$target" -O -parse-as-library -swift-version 5 ${updater[@]+"${updater[@]}"} App/*.swift -o "$dest/Contents/MacOS/GuitarLessons"
codesign --force --sign - "$dest"
codesign --verify --deep --strict "$dest"
echo "Built $dest"
