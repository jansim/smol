#!/bin/sh
# Compresses a file of each kind with the command-line tool, in several ways.
# usage: scripts/smoke-test.sh <smol> <empty folder>
set -eu
smol=$1
dir=$2
files=$dir/files
mkdir -p "$files"
"$(dirname "$0")/make-test-video.sh" "$files/video.mov"
ffmpeg -nostdin -v error -y -f lavfi -i sine=frequency=440:duration=5 -ac 2 "$files/audio.wav"
ffmpeg -nostdin -v error -y -f lavfi -i testsrc2=size=1600x1200 -frames:v 1 "$files/image.png"
ffmpeg -nostdin -v error -y -f lavfi -i mandelbrot=size=1600x1200 -frames:v 1 -q:v 2 "$files/image.jpg"
cp "$(dirname "$0")/../Tests/test-document.pdf" "$files/document.pdf"

"$smol" --help
"$smol" -v -p lossless -x metadata -o "$dir/lossless" "$files"
"$smol" -v -p maximum -x metadata,chapters,cover -o "$dir/maximum" "$files"
"$smol" -v -t video --hardware -f hevc -o "$dir/hardware" "$files"
for file in video.mov audio.m4a image.png image.jpg document.pdf; do
    # Videos keep their container only when it's QuickTime.
    [ -s "$dir/maximum/$file" ] || { echo "missing: $dir/maximum/$file" >&2; ls -l "$dir/maximum" >&2; exit 1; }
done
