#!/bin/bash
set -eu
cd "$(dirname "$0")"
t=$(mktemp -d);trap 'rm -rf "$t"' EXIT
loc=Library/MobileSubstrate/DynamicLibraries
mkdir -p "$t/pkg/$loc" "$t/pkg/DEBIAN"
cat > "$t/pkg/DEBIAN/control" <<END
Package: vn.lvc38.lurosinput
Name: Luros Input
Version: 0.3
Architecture: iphoneos-arm64e
Maintainer: lvc38_
Section: Tweaks
Depends: firmware (>= 16.3), mobilesubstrate
Description: UIKit text input in selected third-party apps. Globe restores stock keyboard.
END
cat > "$t/pkg/$loc/LurosInput.plist" <<END
{ Filter = { Bundles = ( "com.minh-ton.Reynard", "com.facebook.Messenger", "com.facebook.Facebook", "com.burbn.instagram", "net.whatsapp.WhatsApp", "com.hammerandchisel.discord", "ph.telegra.Telegraph", "vn.com.vng.zalo", "com.google.chrome.ios", "com.atebits.Tweetie2", "vn.lvc38.luroskeys" ); }; }
END
"$CC" -target arm64-apple-ios16.3 -isysroot "$SDKROOT" -fobjc-arc -Os -fblocks -DTWEAK -DLurosKeys=LVCInjectedKeys -DLKButton=LVCInjectedButton -c Key.m -o "$t/k.o"
"$LD" -arch arm64 -dylib -platform_version ios 16.3 16.5 -syslibroot "$SDKROOT" -adhoc_codesign -lobjc -lSystem -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore -install_name "@loader_path/.jbroot/$loc/LurosInput.dylib" "$t/k.o" -o "$t/pkg/$loc/LurosInput.dylib"
dpkg-deb --root-owner-group -Zxz -b "$t/pkg" LurosInput_0.3.deb
