#!/bin/bash
# Build hermes.fpk (unsigned, for manual install on your own fnOS).
set -eu
cd "$(dirname "$0")"
FNPACK_VERSION="1.3.4"
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64)  ASSET="fnpack-${FNPACK_VERSION}-linux-amd64" ;;
    Linux-aarch64|Linux-arm*) ASSET="fnpack-${FNPACK_VERSION}-linux-arm" ;;
    Darwin-x86_64) ASSET="fnpack-${FNPACK_VERSION}-darwin-amd64" ;;
    Darwin-arm64)  ASSET="fnpack-${FNPACK_VERSION}-darwin-arm64" ;;
    *) echo "Unsupported platform: $(uname -s)-$(uname -m)" >&2; exit 1 ;;
esac
mkdir -p .tools dist
# Icons live in assets/ as real PNG files; copy them into the package layout.
for f in assets/icon_64.png assets/icon_256.png; do
    [ -f "$f" ] || { echo "Missing icon: $f" >&2; exit 1; }
done
cp -f assets/icon_64.png hermes/ICON.PNG
cp -f assets/icon_256.png hermes/ICON_256.PNG
mkdir -p hermes/app/ui/images
cp -f assets/icon_64.png hermes/app/ui/images/icon_64.png
cp -f assets/icon_256.png hermes/app/ui/images/icon_256.png
if [ ! -x ".tools/fnpack" ]; then
    echo "Downloading fnpack ${FNPACK_VERSION}..."
    curl -fsSL -o ".tools/fnpack" "https://static2.fnnas.com/fnpack/${ASSET}"
    chmod +x ".tools/fnpack"
fi
rm -f hermes.fpk
.tools/fnpack build --nosign --directory hermes
VERSION="$(grep '^version=' hermes/manifest | cut -d= -f2)"
OUT="dist/hermes-${VERSION}.fpk"
mv -f hermes.fpk "$OUT"
ls -lh "$OUT"
(cd dist && sha256sum "hermes-${VERSION}.fpk" > "hermes-${VERSION}.fpk.sha256")
cat "dist/hermes-${VERSION}.fpk.sha256"
