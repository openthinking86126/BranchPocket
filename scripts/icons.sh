#!/bin/sh
# Regenerate platform icons from the vector source with ImageMagick.
set -eu
cd "$(dirname "$0")/.."
ios=ios/BranchPocket/Assets.xcassets/AppIcon.appiconset
mac=mac/BranchPocketMac/Assets.xcassets/AppIcon.appiconset
res=android/app/src/main/res
mkdir -p build "$res/drawable-xxxhdpi"
magick -background none design/icon.svg -strip -alpha off PNG24:"$ios/AppIcon.png"
magick "$ios/AppIcon.png" -modulate 80,96 -strip PNG24:"$ios/AppIcon-Dark.png"
magick "$ios/AppIcon.png" -colorspace Gray -strip PNG24:"$ios/AppIcon-Tinted.png"
magick "$ios/AppIcon.png" \( -size 1024x1024 xc:none -fill white -draw 'roundrectangle 0,0 1023,1023 222,222' \) -compose CopyOpacity -composite -compose over -resize 848x848 -bordercolor none -border 88 -strip build/mac.png
for n in 16 32 64 128 256 512 1024; do
  magick build/mac.png -resize "$n" -strip "$mac/icon_$n.png"
done
sed '/<rect /d' design/icon.svg > build/mark.svg
magick -background none build/mark.svg -resize 330 -gravity center -extent 432x432 -strip "$res/drawable-xxxhdpi/ic_launcher_foreground.png"
magick -size 432x432 xc:'#0e3c47' -strip "$res/drawable-xxxhdpi/ic_launcher_background.png"
magick "$res/drawable-xxxhdpi/ic_launcher_foreground.png" -channel RGB -evaluate set 100% +channel -strip "$res/drawable-xxxhdpi/ic_launcher_monochrome.png"
for entry in "mdpi 48" "hdpi 72" "xhdpi 96" "xxhdpi 144" "xxxhdpi 192"; do
  set -- $entry
  dir="$res/mipmap-$1"
  mkdir -p "$dir"
  magick build/mac.png -resize "$2" -strip "$dir/ic_launcher.png"
  magick "$ios/AppIcon.png" \( -size 1024x1024 xc:none -fill white -draw 'circle 512,512 512,0' \) -compose CopyOpacity -composite -compose over -resize "$2" -strip "$dir/ic_launcher_round.png"
done
