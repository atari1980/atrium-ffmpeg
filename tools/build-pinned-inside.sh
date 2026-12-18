#!/bin/sh
# Run by build-pinned.sh inside the Ubuntu 22.04 container: FFmpeg's tarball in, /out gets
#   atrium-ffmpeg-<v>-linux-x86_64.tar.xz     libavutil.so.NN, libswresample.so.NN, libavcodec.so.NN, libavformat.so.NN
#   atrium-ffmpeg-<v>-windows-x86_64.zip      avutil-NN.dll, swresample-NN.dll, avcodec-NN.dll, avformat-NN.dll
#   ffmpeg-<v>.tar.xz                         FFmpeg's own release tarball, unchanged (the source of both)
#   BUILD-INFO.txt, SHA256SUMS.txt
# Each archive holds one folder, atrium-ffmpeg-<v>-<system>/, with the libraries (Linux: saved under their sonames),
# COPYING.LGPLv2.1, LICENSE.md, README.txt (Windows: and zlib-LICENSE.txt).
set -eu
V=$FFMPEG_VERSION
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends build-essential nasm mingw-w64 xz-utils zip curl ca-certificates \
    pkg-config binutils gnupg zlib1g-dev libz-mingw-w64-dev >/dev/null
# zlib (compressed MP4 headers, compressed MKV tracks): Linux uses the system's libz.so.1 (every Linux has it);
# Windows links it in (the import library removed so only the static one is found).
rm -f /usr/x86_64-w64-mingw32/lib/libz.dll.a

mkdir -p /work && cd /work
curl -fL --retry 3 -o "ffmpeg-$V.tar.xz" "https://ffmpeg.org/releases/ffmpeg-$V.tar.xz"
curl -fL --retry 3 -o "ffmpeg-$V.tar.xz.asc" "https://ffmpeg.org/releases/ffmpeg-$V.tar.xz.asc"
curl -fL --retry 3 -o ffmpeg-devel.asc https://ffmpeg.org/ffmpeg-devel.asc
export GNUPGHOME=/work/gnupg && mkdir -m 700 -p "$GNUPGHOME"
gpg -q --import ffmpeg-devel.asc 2>/dev/null || { echo "FFmpeg's signing key did not import"; exit 1; }
# FFmpeg's release signing key (download.html lists it; the same in FFmpeg's mailing list since 2011): the signature
# must be by it, whatever key file the site served. VALIDSIG's last field is the primary key's fingerprint.
FFMPEG_KEY=FCF986EA15E6E293A5644F10B4322F04D67658D8
SIG=$(gpg --verify --status-fd 1 "ffmpeg-$V.tar.xz.asc" "ffmpeg-$V.tar.xz" 2>/dev/null | sed -n 's/^\[GNUPG:\] VALIDSIG .* \([0-9A-F]*\)$/\1/p')
[ "$SIG" = "$FFMPEG_KEY" ] || { echo "ffmpeg-$V.tar.xz: not signed by FFmpeg's release key (got '$SIG')"; exit 1; }
GOT=$(sha256sum "ffmpeg-$V.tar.xz" | cut -d' ' -f1)
echo "ffmpeg-$V.tar.xz: signed by key $SIG; sha256 $GOT"
if [ -n "$FFMPEG_SHA256" ] && [ "$GOT" != "$FFMPEG_SHA256" ]; then
    echo "ffmpeg-$V.tar.xz: sha256 $GOT, expected $FFMPEG_SHA256"; exit 1
fi
tar xf "ffmpeg-$V.tar.xz"
SRC=/work/ffmpeg-$V

# FFmpeg's own decoders, demuxers, parsers and bitstream filters; nothing from outside FFmpeg but zlib
# (--disable-autodetect, --enable-zlib), no GPL or version-3 parts; only the four libraries the runtime loads.
COMMON="--enable-shared --disable-static --disable-programs --disable-doc --disable-debug --disable-autodetect --enable-zlib
 --disable-avdevice --disable-avfilter --disable-swscale --disable-network --disable-encoders --disable-muxers
 --disable-filters --disable-devices --disable-hwaccels"

build() {  # build <system> <extra configure options...>
    sys=$1; shift
    mkdir -p "/work/build-$sys" && cd "/work/build-$sys"
    # shellcheck disable=SC2086
    "$SRC/configure" --prefix="/work/prefix-$sys" $COMMON "$@" >configure.log 2>&1 || { tail -30 configure.log; exit 1; }
    grep -E "^License:" configure.log | grep -qx "License: LGPL version 2.1 or later" \
        || { echo "$sys: not LGPL 2.1 or later:"; grep "^License" configure.log; exit 1; }
    make -j"$(nproc)" >make.log 2>&1 || { tail -40 make.log; exit 1; }
    make install >install.log 2>&1 || { tail -20 install.log; exit 1; }
    echo "$sys: configure $COMMON $*" | tr '\n' ' ' >>/work/configure-lines.txt
    echo >>/work/configure-lines.txt
}

package() {  # package <system> <files...>: the files given (full paths) into the system's folder
    sys=$1; shift
    d=/work/pkg/atrium-ffmpeg-$V-$sys
    mkdir -p "$d"
    for f in "$@"; do cp "$f" "$d/"; done
    cp "$SRC/COPYING.LGPLv2.1" "$SRC/LICENSE.md" "$d/"
    cat >"$d/README.txt" <<EOF
FFmpeg $V's avutil, swresample, avcodec and avformat libraries, built for Atrium Fresco Lapis's movie player.
FFmpeg is free software under the GNU Lesser General Public License 2.1 or later (COPYING.LGPLv2.1).
Built from FFmpeg's unchanged release tarball, ffmpeg-$V.tar.xz (https://ffmpeg.org/releases/), published next to
this archive together with BUILD-INFO.txt (the exact configure lines and compilers). You may replace these libraries
with your own build of FFmpeg: the runtime loads an FFmpeg 7, 8 or 9 (the library major versions it was built for)
from the game's ffmpeg folder, or the folder [System] ffmpeg_libs names.
EOF
}

# --- Linux x86-64
build linux-x86_64 --enable-pic
L=/work/prefix-linux-x86_64/lib
LIBS=""
for n in avutil swresample avcodec avformat; do
    real=$(readlink -f "$L/lib$n.so")
    soname=$(readelf -d "$real" | sed -n 's/.*SONAME.*\[\(.*\)\]/\1/p')
    strip --strip-unneeded -o "/work/$soname" "$real"
    LIBS="$LIBS /work/$soname"
done
for f in $LIBS; do  # only each other and glibc
    for need in $(readelf -d "$f" | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p'); do
        case "$need" in
            libavutil.so.*|libswresample.so.*|libavcodec.so.*|libz.so.1|libc.so.6|libm.so.6|libpthread.so.0|libdl.so.2|librt.so.1|ld-linux-x86-64.so.2) ;;
            *) echo "$(basename "$f") needs $need (not allowed)"; exit 1 ;;
        esac
    done
done
# shellcheck disable=SC2086
package linux-x86_64 $LIBS
GLIBC=$(for f in $LIBS; do objdump -T "$f"; done | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -1)

# --- Windows x86-64 (mingw-w64, its win32-threads compiler; FFmpeg's own Windows threads; libgcc and zlib linked in)
build windows-x86_64 --target-os=mingw32 --arch=x86_64 --enable-cross-compile --cross-prefix=x86_64-w64-mingw32- \
    --cc=x86_64-w64-mingw32-gcc-win32 --extra-ldflags=-static-libgcc
B=/work/prefix-windows-x86_64/bin
DLLS=""
for n in avutil swresample avcodec avformat; do
    f=$(ls "$B/$n"-*.dll)
    x86_64-w64-mingw32-strip --strip-unneeded "$f"
    DLLS="$DLLS $f"
done
for f in $DLLS; do  # only each other and Windows' own DLLs (allow-list; no compiler runtime or zlib DLL)
    for need in $(x86_64-w64-mingw32-objdump -p "$f" | sed -n 's/.*DLL Name: //p'); do
        case "$(echo "$need" | tr 'A-Z' 'a-z')" in
            avutil-*.dll|swresample-*.dll|avcodec-*.dll|kernel32.dll|msvcrt.dll|user32.dll|advapi32.dll|bcrypt.dll|ole32.dll|shell32.dll|psapi.dll|secur32.dll|ws2_32.dll) ;;
            *) echo "$(basename "$f") needs $need (not on the allowed list: check it is part of Windows)"; exit 1 ;;
        esac
    done
done
# shellcheck disable=SC2086
package windows-x86_64 $DLLS
cp /usr/share/doc/libz-mingw-w64-dev/copyright "/work/pkg/atrium-ffmpeg-$V-windows-x86_64/zlib-LICENSE.txt"

# --- archives, source, notes
cd /work/pkg
tar --owner=0 --group=0 --numeric-owner --sort=name -cJf "/out/atrium-ffmpeg-$V-linux-x86_64.tar.xz" \
    "atrium-ffmpeg-$V-linux-x86_64"
rm -f "/out/atrium-ffmpeg-$V-windows-x86_64.zip"
zip -qr "/out/atrium-ffmpeg-$V-windows-x86_64.zip" "atrium-ffmpeg-$V-windows-x86_64"
cp "/work/ffmpeg-$V.tar.xz" /out/
{
    echo "FFmpeg $V, built $(date -u +%Y-%m-%dT%H:%MZ) in ubuntu:22.04 by tools/ffmpeg/build-pinned.sh"
    echo "Image: $IMAGE"
    echo "Source: ffmpeg-$V.tar.xz from https://ffmpeg.org/releases/, sha256 $GOT, signed by key $SIG"
    echo "Compilers: $(gcc --version | head -1); $(x86_64-w64-mingw32-gcc-win32 --version | head -1); $(nasm -v)"
    echo "zlib: Linux the system's libz.so.1; Windows linked in ($(dpkg-query -W libz-mingw-w64-dev))"
    echo "Linux libraries need $GLIBC or newer."
    echo "Windows DLLs import:"
    for f in $DLLS; do echo "  $(basename "$f"): $(x86_64-w64-mingw32-objdump -p "$f" | sed -n 's/.*DLL Name: //p' | tr '\n' ' ')"; done
    echo "Configure:"
    cat /work/configure-lines.txt
} >/out/BUILD-INFO.txt
cd /out && sha256sum "atrium-ffmpeg-$V-linux-x86_64.tar.xz" "atrium-ffmpeg-$V-windows-x86_64.zip" "ffmpeg-$V.tar.xz" \
    BUILD-INFO.txt >SHA256SUMS.txt
if [ -n "${OWNER:-}" ]; then chown -R "$OWNER" /out; fi
