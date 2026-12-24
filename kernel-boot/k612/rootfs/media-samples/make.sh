#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Yoni Gozman
# Makes the small samples of this directory (synthetic: a stereo tone pair, a
# colour-bar picture and test pattern; no third-party material) with Debian's
# ffmpeg. rootfs/check-inside.sh plays each of them inside the finished image.
# They are committed, so this runs only to change them:
#
#   rtk proxy sh kernel-boot/k612/rootfs/media-samples/make.sh
#
# SECONDS_=N OUT=DIR makes longer ones elsewhere (for a comparison of decoders).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-$HERE}
IMG=p2000-media-samples:1
docker image inspect $IMG > /dev/null 2>&1 || docker build -q -t $IMG - > /dev/null <<'DF'
FROM debian:trixie-slim
RUN apt-get update -q && apt-get install -y -q --no-install-recommends ffmpeg && rm -rf /var/lib/apt/lists/*
DF
docker run --rm -v "$OUT":/o -e D="${SECONDS_:-2}" $IMG sh -euc '
cd /tmp
f="ffmpeg -hide_banner -loglevel error -y"
bx="-fflags +bitexact -flags:v +bitexact -flags:a +bitexact -map_metadata -1"
tags="-metadata title=Tön -metadata artist=OpenP2000 -metadata album=Samples -metadata track=3"
$f -f lavfi -i "aevalsrc=0.2*sin(2*PI*440*t)|0.2*sin(2*PI*660*t):s=44100:d=$D" -c:a pcm_s16le a.wav
$f -f lavfi -i "smptebars=s=64x64:d=1" -frames:v 1 -q:v 8 cover.jpg
$f -f lavfi -i "testsrc=s=320x240:r=10:d=$D" -pix_fmt yuv420p v.y4m
a="-i a.wav -i cover.jpg -map 0:a -map 1:v -c:v copy -disposition:v attached_pic"
$f $a $bx $tags -c:a libmp3lame -b:a 96k -id3v2_version 3 /o/s.mp3
$f $a $bx $tags -c:a flac -sample_fmt s16 /o/s.flac
$f -i a.wav $bx $tags -c:a libvorbis -q:a 2 /o/s.ogg
$f -i a.wav $bx $tags -ar 48000 -c:a libopus -b:a 48k /o/s.opus
$f -i a.wav $bx $tags -c:a pcm_s16le -ar 11025 /o/s.wav
$f -i a.wav $bx $tags -c:a pcm_s16be -ar 11025 -write_id3v2 1 /o/s.aiff
$f $a $bx $tags -c:a aac -b:a 96k -f ipod /o/s-aac.m4a
$f $a $bx $tags -c:a alac -sample_fmt s16p -f ipod /o/s-alac.m4a
h="-c:v libx264 -preset veryfast -profile:v baseline -crf 38 -threads 1"
$f -i v.y4m -i a.wav $bx $h -c:a aac -b:a 64k -movflags +faststart /o/v.mp4
$f -i v.y4m -i a.wav $bx $h -c:a aac -b:a 64k /o/v.mov
$f -i v.y4m -i a.wav $bx $h -c:a aac -b:a 64k /o/v.mkv
$f -i v.y4m -i a.wav $bx $h -bsf:v h264_mp4toannexb -c:a libmp3lame -b:a 64k /o/v.avi
$f -i v.y4m -i a.wav $bx -c:v libvpx-vp9 -b:v 40k -threads 1 -ar 48000 -c:a libopus -b:a 48k /o/v.webm
ls -l /o
'
