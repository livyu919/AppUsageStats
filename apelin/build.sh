#!/bin/sh
set -eu
: "${APELIN_PACKAGE_DIR:?}" "${APELIN_PROJECT_ROOT:?}" "${TMPDIR:?}"
: "${APELIN_BOOTSTRAP:?}" "${APELIN_ARCHITECTURE:?}" "${APELIN_PREFIX?}"
: "${APELIN_BUILD_ID:?}" "${APELIN_TOOLCHAIN_BIN:?}"
work=$(mktemp -d "${TMPDIR:?}aus.XXXXXX")
trap 'rm -rf -- "${work:?}"' EXIT
stage=$work/package
library=$stage$APELIN_PREFIX/Library
hooks=$library/MobileSubstrate/DynamicLibraries
prefs=$library/PreferenceBundles/AppUsageStatsPreferences.bundle
entry=$library/PreferenceLoader/Preferences
mkdir -p "$stage/DEBIAN" "$hooks" "$prefs" "$entry"
support=${APELIN_TOOLCHAIN_BIN%/lib/apelin/toolchains/*}/share/apelin/development
substrate=$support/wiki.qaq.apelin.dev.tweak/support
preferences=$support/wiki.qaq.apelin.dev.preferences/support
archs=arm64e
set --
if [ "$APELIN_BOOTSTRAP" = rootless ]; then
    archs='arm64 arm64e'
    set -- "-Wl,-rpath,$APELIN_PREFIX/Library/Frameworks" "-Wl,-rpath,$APELIN_PREFIX/usr/lib"
fi
for arch in $archs; do
    clang -arch "$arch" -fobjc-arc -dynamiclib -framework Foundation -framework UIKit \
        -I"$substrate/include" -L"$substrate/lib/$APELIN_BOOTSTRAP" -lsubstrate "$@" \
        -Wl,-install_name,@rpath/AppUsageStats.dylib -DAPELIN_PACKAGE_ID='"com.test.appusagestats"' \
        -DAPELIN_BUILD_ID="\"$APELIN_BUILD_ID\"" Sources/Tweak.m -o "$work/tweak-$arch"
    clang -arch "$arch" -fobjc-arc -bundle -framework Foundation -framework UIKit \
        -I"$preferences/include" -F"$preferences/stubs" -framework Preferences -ISources \
        Sources/Preferences/*.m -o "$work/prefs-$arch"
done
lipo -create "$work"/tweak-* -output "$hooks/AppUsageStats.dylib"
lipo -create "$work"/prefs-* -output "$prefs/AppUsageStatsPreferences"
ldid -S "$hooks/AppUsageStats.dylib"
ldid -S "$prefs/AppUsageStatsPreferences"
cp Sources/Preferences/Info.plist Sources/Preferences/Resources/* "${prefs:?}/"
cp Sources/PreferenceLoader.plist "${entry:?}/AppUsageStats.plist"
cat > "$hooks/AppUsageStats.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>Filter</key><dict><key>Bundles</key><array><string>com.apple.springboard</string></array></dict></dict></plist>
EOF
cat > "$stage/DEBIAN/control" <<EOF
Package: com.test.appusagestats
Name: 应用使用统计
Version: 2.2.20
Architecture: $APELIN_ARCHITECTURE
Description: 统计所有应用的使用时长，支持日/周/月/累计查看
Maintainer: Liv
Author: Liv
Section: Tweaks
Icon: https://raw.githubusercontent.com/livyu919/app-usage-icons/main/icon.png
Depends: mobilesubstrate, preferenceloader, firmware (>= 16.0)
EOF
dpkg-deb -b --root-owner-group "$stage" "${APELIN_PACKAGE_DIR:?}/AppUsageStats.deb"
