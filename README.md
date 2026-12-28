<img src="docs/icon.png" width="128" alt="">

# smol

A small native macOS app that shrinks videos, audio, images and PDFs.

Drop files anywhere in the window or onto the Dock icon, turn the dial to how strongly to compress and press
**Compress**. The window shows the original turning into the compressed file, with both sizes and how much
was saved. Drop several files or a whole folder to compress them all at once. Earlier files are one click
away in the history sidebar.

smol replaces [smol-pdf](https://github.com/jansim/smol-pdf) and [smol-vid](https://github.com/jansim/smol-vid),
and takes over their histories.

## One type at a time

The switcher at the top picks the type of file the window is for, and with it the colors, which are
those of the fish in the icon: PDF (red), images (green), audio (yellow) and video (purple). ⌘1 to ⌘4 switch
too. Usually you don't have to: smol switches by itself to the type of the files you drop.

Each type keeps its own files, dial and settings, so you can compress a batch of videos and look after some
images meanwhile; a dot in the switcher marks types that are busy. When you drop a folder with several types,
smol starts with one and offers to add the others to their own lists.

## Features

- **Profiles**: Lossless, Low, Medium, High and Maximum for every type, plus your own changes to them.
- **Lossless really is lossless**: not a pixel or sample changes; only what you remove goes.
- **Never larger than needed**: pictures are only ever scaled down, frame rates only lowered, and audio that
  is already small enough is kept as it is. The original is kept when compression wouldn't make a file smaller.
- **Batches**: drop several files or folders (which are searched recursively) and they're listed with what
  compressing each one saved. Drop more to add them.
- **Output**: keep both (next to the original, with a suffix), save to a folder, or replace the original
  (which goes to the Trash). Choose it right above the Compress button.
- **Start automatically**: optionally compress files as soon as they are added.
- **Progress**: with the time remaining when a run takes longer. Cancel it at any time; files not done yet
  stay as they were.
- **Compare**: look at (or listen to) the original and the result closely, in the way that suits the type.
- **Compress again** with another profile: it starts from the original, also when that is in the Trash.
- **Revert** a file, a batch or an entry in the history: the compressed file goes to the Trash and a replaced
  original comes back from it.
- **Command-line tool** `smol` with the same profiles.

| | Reads | Writes | Settings | Compare |
| --- | --- | --- | --- | --- |
| **Video** | everything ffmpeg does: MP4, MOV, MKV, WebM, AVI, … | MP4 or MOV, as H.264 or HEVC | codec, quality, resolution, frame rate, hardware encoding, audio bitrate; remove audio, metadata, chapters, subtitles | played in sync, side by side or with a slider, zoomed up to 8× |
| **Audio** | MP3, M4A, WAV, AIFF, FLAC, Ogg, Opus, WMA, … | AAC, MP3, Opus, FLAC, Apple Lossless | format, bitrate, mono; remove metadata, cover art | two waveforms, switching between them while playing |
| **Images** | JPEG, PNG, HEIC, TIFF, BMP, WebP | JPEG, PNG, HEIC | quality, size, format; remove metadata | side by side or with a slider, zoomed up to 8× |
| **PDF** | PDF, also password-protected | PDF | image quality and resolution, 1-bit scans, grayscale; remove metadata, editing data, annotations, bookmarks, attachments, JavaScript | side by side, scrolled in sync |

Videos and audio are compressed with [ffmpeg](https://ffmpeg.org), which smol doesn't bundle: install it with
Homebrew (`brew install ffmpeg`). Images and PDFs work without it.

## Install

smol needs macOS 14 or later. Releases are universal: they run on Apple silicon and Intel Macs.

### With Homebrew

```sh
brew install --cask jansim/tools/smol
```

This puts the latest release of smol in Applications and the command-line tool `smol` on your `PATH`. It
doesn't install ffmpeg, which only videos and audio need: smol finds the one you have, or tells you how to
install it (`brew install ffmpeg`).

Use the full name `jansim/tools/smol` the first time: installing a cask by its full name is
how you tell Homebrew to trust it. Homebrew 6 and later won't load casks from other taps until you trust them.
The cask always points at the newest release, so a plain `brew upgrade` does not notice new ones;
`brew upgrade --greedy smol` fetches it. `brew uninstall --cask --zap smol` removes it, including its settings
and history.

### By hand

Download `smol.zip` from the [latest release](https://github.com/jansim/smol/releases/latest), unzip it
and move smol to Applications. For videos and audio, install ffmpeg too (`brew install ffmpeg`). The
command-line tool is inside the app (see [Command line](#command-line)), and in the release on its own as
`smol-cli.tar.gz`.

smol looks for ffmpeg and ffprobe in `/opt/homebrew/bin`, `/usr/local/bin` and `/opt/local/bin` (Homebrew and
MacPorts), then on `PATH`. To use another ffmpeg, set `SMOL_FFMPEG` to its path (ffprobe must be next to it),
e.g. `launchctl setenv SMOL_FFMPEG /path/to/ffmpeg` for the app.

### "Apple could not verify smol"

Apple only notarizes apps for members of its paid developer program, so smol is signed ad hoc and not
notarized. When you download it with a browser, macOS refuses to open it the first time. To open it anyway:

- Try to open it once. Then go to **System Settings → Privacy & Security**, click **Open Anyway** next to the
  message about smol, and confirm. Or:
- Remove the quarantine flag that the browser put on the download:
  `xattr -dr com.apple.quarantine /Applications/smol.app` (and `xattr -d com.apple.quarantine smol` for the
  separate command-line tool).

The Homebrew cask removes the quarantine flag for you after installing. If you would rather not trust a
prebuilt app, build it from source.

## Command line

The Homebrew cask puts `smol` on your `PATH`. Otherwise it is at
`/Applications/smol.app/Contents/Resources/smol` (or use `swift run smol …` in a checkout). It takes files of
all types at once and gives each the settings that apply to it:

```sh
smol ~/Desktop/holiday                       # everything in a folder, recursively
smol -t image,pdf -p high ~/Documents        # only images and PDFs, stronger
smol -f hevc -q 50 -r 720 --fps 30 clip.mov  # codec, quality, resolution, frame rate
smol -f mp3 -a 96 --mono lecture.wav         # audio format and bitrate
smol -p lossless -x metadata photo.jpg       # not a pixel changes; no location or camera details
smol -v -o ~/Desktop/small *.mp4             # write into a folder; show how it was done
smol --help
```

## Build

Requires macOS 14 or later and Xcode 26 (or 16, without the layered icon). ffmpeg is needed for running the
tests. The bundled libraries are submodules: clone with `--recurse-submodules`, or run
`git submodule update --init`.

```sh
scripts/build-app.sh && open build/smol.app
```

`ARCHS="arm64 x86_64" scripts/build-app.sh` builds universal binaries. Pushing a tag such as `v2.0` builds
them with that version, tries the command-line tool on a file of each type and publishes the zipped app
(`smol.zip`) and the command-line tool (`smol-cli.tar.gz`) in a GitHub release. The Homebrew cask, in
[jansim/homebrew-tools](https://github.com/jansim/homebrew-tools), always installs the latest release, so it
needs no update. A release published in the GitHub UI, new or from a draft, is built the same way and gets the
binaries uploaded in place, keeping its notes. GitHub starts no workflow for drafts, so to fill a draft, run
the Release workflow by hand with its tag.

For development, `swift run SmolApp` starts the app without bundling, and `swift test` runs the tests. All but
the app also builds on Linux, without HEIC, TIFF, BMP and WebP, which come from macOS.

The icon is `Resources/AppIcon.icon`, for Icon Composer. `Resources/AppIcon.icns` is a flat version for builds
without Xcode 26.

## How it works

Everything that is the same for all types is shared: choosing where files go, replacing and reverting,
batches, history, the dial, the stage and the comparison's zoom. What differs is in one module per type:

| Path | Contents |
| --- | --- |
| `Sources/SmolCore` | What all types share: `CompressionSettings`, which every module implements, and the `Compressor` around it (no UI) |
| `Sources/SmolVideo`, `SmolAudio` | Modules on top of `SmolFFmpeg`, which finds and runs ffmpeg |
| `Sources/SmolImage` | Module for images, with a codec per format in `Formats` |
| `Sources/SmolPDF` | Module for PDFs |
| `Sources/SmolModules` | Lists the modules and finds the files each can compress |
| `Sources/SmolImageEngine`, `SmolPDFEngine`, `SmolCodecs` | C++ engines for JPEG, PNG and PDF |
| `Sources/SmolApp` | SwiftUI app: `Model`, the shared `Views`, and per type in `Modules` its settings form, thumbnail and comparison |
| `Sources/smol` | Command-line tool |
| `Vendor/` | [qpdf](https://github.com/qpdf/qpdf), [MozJPEG](https://github.com/mozilla/mozjpeg), [libdeflate](https://github.com/ebiggers/libdeflate) and [LodePNG](https://github.com/lvandeve/lodepng) |

To add a type, add a case to `MediaKind`, a module that implements `CompressionSettings`, and its colors and
views in `Sources/SmolApp/Modules`. To add an image format, add an `ImageCodec`.

**Videos and audio.** Each file is read with ffprobe, then ffmpeg runs with arguments made for that file and
the settings (`smol -v` prints them). Videos are encoded at a constant quality, so a simple clip gets small and
a busy one stays sharp: H.264 with `libx264` at CRF 18 (quality 100%) to 34 (0%), HEVC with `libx265` at CRF 20
to 36, or with VideoToolbox. Lossless copies the streams. Audio is encoded at the bitrate per stereo pair,
unless it already is at a lower one. Lossless audio turns uncompressed audio into FLAC and copies the rest.

**Images.** JPEGs are encoded with MozJPEG; lossless only stores their coefficients more efficiently. PNGs are
reduced to a palette with dithering when that stays close enough to the original for the chosen quality,
stored in the smallest form by LodePNG and packed with libdeflate; lossless does only that. HEIC is written by
macOS, which also reads the formats that are converted: TIFF, BMP and WebP become JPEG, or PNG when they have
transparent parts. Color profiles and orientation always stay.

**PDFs.** qpdf rewrites the file with compact streams; images are downsampled, encoded again with MozJPEG or,
for black-and-white scans, as 1-bit images, whenever that makes them smaller.

## Known limitations

- A list holds one type of file at a time.
- Animated images (GIF, animated WebP) and camera RAW files aren't supported. Images with several pages or
  frames are left alone.
- HDR videos are re-encoded without their HDR metadata, so colors may look flatter. Use Lossless for them.
- Re-encoding keeps a video's first picture stream; picture-based subtitles (DVD, Blu-ray) and attachments are
  dropped. Lossless keeps everything except data streams.
- Hardware encoding at constant quality needs an Apple silicon Mac.
- Quick Look and the comparison of videos use macOS's own players, which can't play some formats (such as WebM)
  as originals.

## Licenses

smol is MIT-licensed. It includes qpdf (Apache 2.0), MozJPEG (IJG and BSD-style licenses), libdeflate (MIT)
and LodePNG (zlib license), whose licenses are in the app under `Contents/Resources/Licenses`. It doesn't
include ffmpeg; it runs the one you installed, under that one's license (LGPL or GPL, depending on how it was
built).
