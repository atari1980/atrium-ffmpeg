# FFmpeg for Atrium Fresco Lapis

Builds of [FFmpeg](https://ffmpeg.org)'s avutil, swresample, avcodec and avformat libraries, used by the Atrium Fresco
Lapis runtime to play games' movies. A game's build downloads the pinned version from here once and puts it in the
game's `ffmpeg` folder; nothing else of the runtime is here.

## What is in a version's folder (e.g. `9.1/`)
A new version is added as a new folder and never changed afterwards: the runtime's pin downloads by the commit that
added it.

- `atrium-ffmpeg-<version>-linux-x86_64.tar.xz`: the four libraries for Linux x86-64 (glibc 2.35 or newer, and the
  system's zlib, `libz.so.1`).
- `atrium-ffmpeg-<version>-windows-x86_64.zip`: the four DLLs for Windows x86-64 (zlib built in).
- `ffmpeg-<version>.tar.xz`: FFmpeg's own release tarball, unchanged: the complete source of both (signed by FFmpeg's
  release key FCF986EA15E6E293A5644F10B4322F04D67658D8).
- `BUILD-INFO.txt`: the container image, compilers and exact configure lines; `SHA256SUMS.txt`.

## Licence
FFmpeg is free software under the GNU Lesser General Public License, version 2.1 or later (`COPYING.LGPLv2.1`). These
builds contain only FFmpeg's own code (its decoders, demuxers, parsers and bitstream filters, no encoders, muxers,
filters, devices, network or programs) and zlib (zlib licence; the Windows archive includes it). Each archive carries
the licence texts and a README. You may replace the libraries with your own build of FFmpeg.

## Making a build
`tools/build-pinned.sh [new output folder]` on a Linux machine with podman or docker: it builds both systems in an
Ubuntu 22.04 container from FFmpeg's release tarball, after checking FFmpeg's signature and the tarball's sha256. The
same script is kept in the runtime as `tools/ffmpeg/build-pinned.sh`.
