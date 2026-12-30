#!/bin/zsh
# Builds "Project Master.dmg". Usage: ./build.sh [version]
set -euo pipefail
cd "${0:A:h}"
VERSION="${1:-1.2.5.1}"
NAME="Project Master"
APP="build/stage/$NAME.app"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/bin

# The two app builds, the tests and the icon don't depend on each other, so run them together.
PIDS=()
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $ARCH-apple-macos14.0 Sources/*.swift -o build/bin/app-$ARCH & PIDS+=($!)
done
swiftc -O -swift-version 5 Sources/{Day,Plan,Model,Sections,Merge,Schedule,Version}.swift Tests/{main,Sample}.swift -o build/bin/tests & PIDS+=($!)
xcrun actool Tools/AppIcon.icon --compile "$APP/Contents/Resources" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 14.0 --output-partial-info-plist build/icon.plist --errors --warnings > build/icon.log & PIDS+=($!)
for P in $PIDS; do wait $P; done

build/bin/tests
lipo -create build/bin/app-* -output "$APP/Contents/MacOS/$NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundleExecutable</key><string>$NAME</string>
<key>CFBundleIdentifier</key><string>local.project-master</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>$NAME Project</string>
<key>CFBundleTypeRole</key><string>Editor</string>
<key>LSHandlerRank</key><string>Owner</string>
<key>LSItemContentTypes</key><array><string>local.project-master.project</string></array>
</dict></array>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>local.project-master.project</string>
<key>UTTypeDescription</key><string>$NAME Project</string>
<key>UTTypeConformsTo</key><array><string>public.json</string></array>
<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>projectmaster</string></array></dict>
</dict></array>
</dict></plist>
PLIST

codesign --force --options runtime --sign - "$APP"
codesign --verify --strict "$APP"
ln -s /Applications build/stage/Applications
hdiutil create -quiet -ov -volname "$NAME" -srcfolder build/stage -format UDZO "$NAME.dmg"
echo "Built $PWD/$NAME.dmg"

# Leave only the DMG behind, so Spotlight does not list a second copy of the app.
rm -rf build
