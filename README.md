<p align="center"><img src="docs/images/shutterpad.svg" width="70" alt=""></p>
<h1 align="center">ShutterPad</h1>
<p align="center"><strong>Sony A74 Sound Edition</strong><br>
Turn your Mac trackpad into a two-stage shutter. Press to focus, then press deeper to shoot.</p>

<p align="center"><a href="https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.6/ShutterPad.zip"><strong>↓ Download for Mac</strong></a> &nbsp; · &nbsp; <a href="#homebrew">Homebrew</a> &nbsp; · &nbsp; <a href="README.zh-TW.md">Traditional Chinese</a></p>

<p align="center"><img src="docs/images/a74-edition.webp" width="1040" alt="A green focus point on a Mac trackpad connects to a mirrorless camera through a sound wave."></p>

<p align="center"><a href="https://github.com/shawn-t516/ShutterPad/releases/tag/v0.2.6">0.2.6 · Build 13</a> &nbsp;·&nbsp; macOS 13+ &nbsp;·&nbsp; Force Touch &nbsp;·&nbsp; Apple notarized</p>

## Two sounds that started it all

I love the little beep when the **Sony α7 IV** locks focus, and the snap of the shutter a moment later. I built ShutterPad to put that sequence under one fingertip on my Mac.

Both sounds in 0.2.6 come from a real Sony α7 IV. A half-press plays the 120 ms double beep. Press deeper to hear the full 156 ms mechanical shutter cycle and feel it through the trackpad. Click either waveform to listen.

<p align="center"><a href="https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/Sounds/focus.wav"><img src="docs/images/focus-wave.svg" width="49%" alt="Listen to the focus beep, 120 milliseconds"></a> <a href="https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/Sounds/shutter.wav"><img src="docs/images/shutter-wave.svg" width="49%" alt="Listen to the shutter click, 156 milliseconds"></a></p>

ShutterPad simulates the shutter without opening your camera or taking a photo. You can adjust the volume, haptics and green focus squares independently.

## Try a half-press

Open the viewfinder from the aperture icon in the menu bar. Place the pointer inside and press with one finger until the green focus square lights up. Keep your finger down and press deeper for the shutter. Lift fully to reset.

| Mode | What you hear |
| :--- | :--- |
| <img src="docs/images/single.svg" width="25" alt=""> **Single** | One click per deep press. |
| <img src="docs/images/triple.svg" width="25" alt=""> **Three-shot** | Hold for three clicks. Ease off to stop early. |
| <img src="docs/images/continuous.svg" width="25" alt=""> **Continuous** | About six clicks per second until you ease off. |

![Three-shot example. A half-press focuses, a deeper hold fires three times, and release resets the shutter.](docs/images/pressure.svg)

## Make the whole display your viewfinder

Turn on **Background** in the menu bar. You can now press over another app, even with the viewfinder hidden. Try a blank area first because the other app still receives your clicks and drags. Turn Background off to return to the viewfinder alone. It starts off at every launch.

![Illustrated background example. Eight green focus squares follow the edge of the sail next to the pointer.](docs/images/background-focus.svg)

*In this illustration, ShutterPad’s focus algorithm picked eight points along the mast. You can get the same effect over an image by enabling cross-app pixel focus.*

## Install

[Download ShutterPad 0.2.6](https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.6/ShutterPad.zip), unzip it and drag **ShutterPad.app** to **Applications**. In **System Settings → Trackpad**, turn on **Force Click and haptic feedback**. The app interface is in Traditional Chinese. The control names here are English translations.

### Homebrew

```sh
brew tap shawn-t516/shutterpad https://github.com/shawn-t516/ShutterPad.git
brew install --cask shutterpad
open -a ShutterPad
```

In 0.2.5, choose **Check for Updates** from the menu bar. If you downloaded 0.2.4 or earlier, install 0.2.6 once to get the built-in updater. For Homebrew installations, run `brew update && brew upgrade --cask shutterpad`.

### Tested on a real Mac

| Hardware | System | Verified on this Mac |
| --- | --- | --- |
| [MacBook Air, 13-inch, M3, 2024](https://support.apple.com/en-us/102869) · Mac15,12 · built-in Force Touch trackpad | macOS 27.3 (26C62) | **0.2.6 (13)** Both new recordings played from the sound preview controls.<br>**0.2.5 (12)** Both sounds fired while another app was active. |

The universal app targets Apple silicon and Intel Macs running macOS 13 or later. Background pressure sensing has been calibrated on the Mac above. Other MacBooks and external Magic Trackpads have yet to be tested.

<details>
<summary><strong>Why might I hear only the focus beep?</strong></summary>

Some apps deliver clicks without the second pressure stage. On a built-in Force Touch trackpad, ShutterPad can also detect a deep press from measured force using the private macOS MultitouchSupport framework. That interface can change with macOS. If it is unavailable, the shutter relies on native pressure events. Try the same press in the viewfinder and check the last background press in the menu.

</details>

<details>
<summary><strong>What does ShutterPad read?</strong></summary>

Background mode observes pressure, the primary mouse button and pointer position. It never reads keystrokes. Turning it off stops the global and trackpad monitors.

Cross-app pixel focus is optional. It needs macOS 14 or later and Screen Recording permission. While focused, ShutterPad analyzes a 176 × 112 point area near the pointer on your Mac. It never saves or uploads the image. Without permission, a single square still works. Sound and haptics work independently.

</details>

<details>
<summary><strong>How do updates work?</strong></summary>

**About ShutterPad** shows the version and build. Use **Check for Updates** at any time, enable daily checks, or turn on automatic updates to download signed releases and install them when you quit. Both automatic options start off. Updates use a [signed Sparkle feed](https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/appcast.xml).

</details>

<details>
<summary><strong>Build from source or migrate an older tap</strong></summary>

Install Xcode Command Line Tools, then run the following commands.

```sh
git clone https://github.com/shawn-t516/ShutterPad.git
cd ShutterPad
./build.command
```

The script runs the tests, builds the universal app and opens it. Use `./build.command --package` to create `build/ShutterPad.zip`. The first build downloads Sparkle 2.11.0 and verifies its SHA-256 digest.

If you used the retired standalone tap, quit ShutterPad, run `brew uninstall --cask shutterpad` and `brew untap shawn-t516/shutterpad`, then follow the Homebrew steps above.

</details>

[Release notes](https://github.com/shawn-t516/ShutterPad/releases) · [Report an issue](https://github.com/shawn-t516/ShutterPad/issues)

ShutterPad is an independent project. Sony does not sponsor or endorse it.
