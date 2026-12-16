#!/bin/bash
# Regenerate launch assets without touching the assistant's profile picture.
set -euo pipefail
[[ $# -eq 2 ]] || { echo "Usage: $0 square-artwork notification-silhouette" >&2; exit 2; }
icon=$(realpath "$1")
silhouette=$(realpath "$2")
cd "$(dirname "$0")/../app"
work=$(mktemp -d ./icons.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
# Decode by content, not suffix. Input A is a JPEG with a .png extension.
magick "$icon" -auto-orient -resize 1024x1024 -strip "PNG24:$work/icon.png"
magick "$silhouette" -resize 512x512 -gravity center -background none -extent 512x512 -strip "PNG32:$work/mono.png"
cat >"$work/config.yaml" <<EOF
flutter_launcher_icons:
  android: true
  ios: true
  remove_alpha_ios: true
  image_path: "$work/icon.png"
  adaptive_icon_background: "#F9C4BB"
  adaptive_icon_foreground: "$work/icon.png"
  adaptive_icon_foreground_inset: 8
  adaptive_icon_monochrome: "$work/mono.png"
  macos:
    generate: true
    image_path: "$work/icon.png"
EOF
# The generator also rewrites unrelated Xcode settings. Only update the existing AppIcon asset set.
cp ios/Runner.xcodeproj/project.pbxproj "$work/project.pbxproj"
trap 'cp "$work/project.pbxproj" ios/Runner.xcodeproj/project.pbxproj; rm -rf "$work"' EXIT
dart run flutter_launcher_icons --file "$work/config.yaml"
res=android/app/src/main/res
# 108dp layer. The motif occupies 60% of A, so the inset yields a 54dp logo.
# The theme silhouette is wider (81% of the padded layer), so inset it by 18%.
cat > "$res/mipmap-anydpi-v26/ic_launcher.xml" <<'XML'
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_modori_peach"/>
    <foreground>
        <inset android:drawable="@drawable/ic_launcher_foreground" android:inset="8%"/>
    </foreground>
    <monochrome>
        <inset android:drawable="@drawable/ic_launcher_monochrome" android:inset="18%"/>
    </monochrome>
</adaptive-icon>
XML
for pair in mdpi:24 hdpi:36 xhdpi:48 xxhdpi:72 xxxhdpi:96; do
    w=${pair#*:}
    magick "$work/mono.png" -resize "${w}x${w}" -strip "PNG32:$res/drawable-${pair%:*}/ic_modori_notification.png"
done
magick "$work/icon.png" -resize 144x144 -strip assets/images/app-icon.png
for scale in 1 2 3; do
    suffix="@${scale}x"
    if [[ "$scale" = 1 ]]; then suffix=""; fi
    magick "$work/icon.png" -resize "$((scale*96))x$((scale*96))" -strip "ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage$suffix.png"
done
test -s macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png
test -s ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png
test -s "$res/drawable-xxxhdpi/ic_launcher_monochrome.png"
