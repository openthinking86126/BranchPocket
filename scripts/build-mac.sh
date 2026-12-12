#!/bin/sh
# Create a universal, locally signed ZIP. Never request an Apple account or upload.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
work=$(mktemp -d "$PWD/build/package.XXXXXXXX")
app="$work/DerivedData/Build/Products/Release/BranchPocket.app"
xcodebuild -project BranchPocket.xcodeproj -scheme BranchPocketMac -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$work/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM= CODE_SIGN_IDENTITY= \
  DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=all \
  ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO -quiet build
codesign --force --sign - --timestamp=none "$app"
# A fresh ZIP removes filesystem owners, timestamps, extended attributes and Finder metadata.
/usr/bin/python3 - "$app" "$work/BranchPocket-Mac.zip" <<'PYTHON'
import sys
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

app = Path(sys.argv[1])
with ZipFile(sys.argv[2], "w") as archive:
    for item in sorted(app.rglob("*")):
        if item.is_symlink():
            raise SystemExit("Unexpected symlink in app")
        if item.is_file():
            info = ZipInfo(item.relative_to(app.parent).as_posix())
            info.external_attr = (0o100755 if item.stat().st_mode & 0o111 else 0o100644) << 16
            archive.writestr(info, item.read_bytes(), compress_type=ZIP_DEFLATED)
PYTHON
ditto -x -k "$work/BranchPocket-Mac.zip" "$work/verify"
app="$work/verify/BranchPocket.app"
codesign --verify --all-architectures --deep --strict "$app"
archs=$(lipo -archs "$app/Contents/MacOS/BranchPocket")
for arch in arm64 x86_64; do
  echo "$archs" | grep -qw "$arch"
  details=$(codesign --display --arch "$arch" -vv "$app" 2>&1)
  echo "$details" | grep -Fx 'Signature=adhoc'
  echo "$details" | grep -Fx 'TeamIdentifier=not set'
done
if find "$app" \( -name '*.provisionprofile' -o -name '*.mobileprovision' -o -name '*.dSYM' -o -name '*.p8' \) | grep -q .; then
  echo 'Unexpected signing material or debug symbols' >&2
  exit 1
fi
if LC_ALL=C grep -aEq '/Users/|Apple Development:|Developer ID Application:' "$app/Contents/MacOS/BranchPocket"; then
  echo 'Unexpected developer metadata' >&2
  exit 1
fi
mv "$work/BranchPocket-Mac.zip" build/
(cd build && shasum -a 256 BranchPocket-Mac.zip > BranchPocket-Mac.zip.sha256)
echo "Verified build/BranchPocket-Mac.zip"
