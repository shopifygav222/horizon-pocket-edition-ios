#!/bin/bash
set -eu
cd "$(dirname "$0")"
t=$(mktemp -d);trap 'rm -rf "$t"' EXIT
loc=Library/MobileSubstrate/DynamicLibraries
mkdir -p "$t/pkg/$loc" "$t/pkg/DEBIAN"
cat > "$t/pkg/DEBIAN/control" <<END
Package: vn.lvc38.lurosinput
Name: Luros Input
Version: 0.10
Architecture: iphoneos-arm64e
Maintainer: lvc38_
Section: Tweaks
Depends: firmware (>= 16.3), mobilesubstrate
Description: Translation and manually saved clipboard snippets for existing keyboards.
END
cat > "$t/pkg/$loc/LurosInput.plist" <<END
{ Filter = { Bundles = ( "com.apple.UIKit" ); }; }
END
"$CC" -target arm64-apple-ios16.3 -isysroot "$SDKROOT" -fobjc-arc -Os -fblocks -c Tools.m -o "$t/k.o"
"$LD" -arch arm64 -dylib -platform_version ios 16.3 16.5 -syslibroot "$SDKROOT" -adhoc_codesign -lobjc -lsqlite3 -lSystem -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore -install_name "@loader_path/.jbroot/$loc/LurosInput.dylib" "$t/k.o" -o "$t/pkg/$loc/LurosInput.dylib"
cp Languages.LICENSE "$t/pkg/$loc/LurosInput.LICENSE"
dpkg-deb --root-owner-group -Zxz -b "$t/pkg" LurosInput_0.10.deb
