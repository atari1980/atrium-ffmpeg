#!/bin/sh
# Builds the runtime's pinned FFmpeg (docs/video.md, "The pinned FFmpeg"): the four libraries the movie player loads
# (avutil, swresample, avcodec, avformat) for Linux x86-64 and Windows x86-64, from FFmpeg's own release tarball,
# with FFmpeg's own decoders, demuxers and parsers only: no external libraries, so the result is LGPL 2.1 or later
# and its whole source is FFmpeg's tarball (copied next to the archives) plus the configure lines in BUILD-INFO.txt.
#
#   tools/ffmpeg/build-pinned.sh [output folder]      (default: ./ffmpeg-pinned-out)
#
# The output folder must be new or empty (podman relabels it for the container). Needs podman (Fedora has it) or docker. Everything is built inside an Ubuntu 22.04 container, so the Linux
# libraries need only glibc 2.35 or newer (Ubuntu 22.04, Debian 12, Fedora 36 and later), whatever the machine
# running this has. Nothing is installed on the machine itself. About 15-30 minutes.
#
# Made once per pin. The output's three archives and SHA256SUMS.txt are uploaded to the public release the pin names
# (third_party/ffmpeg/pinned.cmake), and their sha256 copied into the pin.
set -eu

FFMPEG_VERSION=9.1
# The release tarball's sha256 (the Dec 18 build, signed by FFmpeg's release key): a build fails if it differs. A new pin
# (FFmpeg version) clears it for one build: FFMPEG_SHA256= tools/ffmpeg/build-pinned.sh; then its new value goes here.
FFMPEG_SHA256=${FFMPEG_SHA256-1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433}
IMAGE=docker.io/library/ubuntu:22.04

DIR=${1:-ffmpeg-pinned-out}
if [ -e "$DIR" ] && [ -n "$(ls -A "$DIR" 2>/dev/null)" ]; then echo "$DIR is not empty: give a new folder."; exit 1; fi
OUT=$(mkdir -p "$DIR" && cd "$DIR" && pwd)
case "$OUT" in *:*|*,*) echo "The output folder's path may not contain ':' or ','."; exit 1 ;; esac
HERE=$(cd "$(dirname "$0")" && pwd)

if command -v podman >/dev/null 2>&1; then RUN=podman
elif command -v docker >/dev/null 2>&1; then RUN=docker
else echo "podman or docker is needed. On Fedora:  sudo dnf install podman"; exit 1; fi

echo "=== Building FFmpeg $FFMPEG_VERSION (Linux and Windows) in $IMAGE with $RUN; output: $OUT ==="
"$RUN" pull -q "$IMAGE" >/dev/null
DIGEST=$("$RUN" image inspect --format '{{index .RepoDigests 0}}' "$IMAGE" 2>/dev/null || echo "$IMAGE (digest unknown)")
# (the inside script is passed on standard input and saved in the container, then run with no input, so nothing it
# runs can read it; nothing else of this machine is shared with the container)
# (OWNER, docker only: the files would be root's, so they are given back to whoever ran this; rootless podman's
# are the user's already)
"$RUN" run --rm -i -v "$OUT:/out:Z" -e FFMPEG_VERSION="$FFMPEG_VERSION" -e FFMPEG_SHA256="$FFMPEG_SHA256" \
    -e IMAGE="$DIGEST" -e OWNER="$([ "$RUN" = docker ] && echo "$(id -u):$(id -g)")" "$IMAGE" \
    sh -c 'cat >/build.sh && exec sh /build.sh </dev/null' <"$HERE/build-pinned-inside.sh"
echo
echo "=== Done. Files in $OUT: ==="
ls -l "$OUT"
cat "$OUT/SHA256SUMS.txt"
