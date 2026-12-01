<img src="Resources/Icon.svg" width="72" height="72" alt="">

# simple VA merge

**English** · [Русский](README.ru.md)

Combine the picture from one MP4 with the sound from another. Use **Simple** for a single pair or **Batch** for a course folder. SVAM is a free, local Mac app built with AppKit and AVFoundation.

<img src="docs/simple-en.png" alt="Simple mode with Lesson 01.mp4 and Narration.mp4 selected" width="570">

## Install

Open `SVAM.dmg`, drag **simple VA merge** into **Applications**, and launch it. The language menu in the upper-right corner switches between English and Russian and remembers your choice.

| Mac | Deployment target |
| --- | --- |
| Intel | macOS Catalina 10.15 or later |
| Apple Silicon | macOS Big Sur 11 or later |

One disk image contains both architectures. Local builds use an ad hoc signature.

## Merge a pair

Select the **Video** and **Audio** MP4 files, then click **Merge**. If the video has its own sound, SVAM uses the audio from the second file. `Lesson.mp4` produces `Lesson-with-audio.mp4` beside the source video.

SVAM copies the video stream and compatible audio. When the sound needs conversion for the output MP4, it encodes only the audio as AAC. Both tracks start at zero and keep their individual durations, including when one is longer.

## Merge a folder

Select a course or a single lesson folder. The app scans first, shows the number of output files and lists skipped folders with their reasons. Click **Merge** to process the queue in natural folder order.

```text
Course/
└── Topic 1/
    ├── Lesson 2/
    │   ├── Screen.mp4
    │   └── Voice.mp4
    └── Lesson 2.mp4        ← result
```

A leaf folder must contain exactly two regular MP4 files. One must have video and the other must contain only audio. Finder’s `.DS_Store` is ignored. If both MP4s already contain video and audio, the folder is listed as skipped.

Each completed file is saved under the lesson folder’s name in its parent folder. If `Lesson 2.mp4` exists, SVAM writes `Lesson 2_v2.mp4`, then `_v3` or the next free number. Simple mode follows the same numbering rule.

## Build and test

Use a Mac with current Xcode Command Line Tools and a macOS SDK that can target Intel 10.15 and arm64 11. Run these commands from the repository root.

```sh
make app
make dmg
make test
```

The first two commands create `simple VA merge.app` and `SVAM.dmg` in the project folder. The app uses system frameworks. The test suite also needs Python 3, `ffmpeg` and `ffprobe`. On Apple Silicon it uses Rosetta for the Intel checks.

The suite compares compressed packets, checks AAC conversion, different lengths and start offsets, exercises the queue and versioned saves, and drives both AppKit modes in both languages. Launch and export have been verified natively on Apple Silicon and through Rosetta. A run on an Intel Mac with Catalina remains the final compatibility check.
