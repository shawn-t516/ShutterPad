<p align="center"><img src="docs/images/shutterpad.svg" width="96" alt="ShutterPad focus ring"></p>
<h1 align="center">ShutterPad</h1>
<p align="center"><strong>Turn your MacBook trackpad into a two-stage camera shutter.</strong></p>
<p align="center">
  <a href="https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.1/ShutterPad.zip">Download 0.2.1 beta</a> ·
  <a href="#install">Homebrew</a> ·
  <a href="README.zh-TW.md">繁體中文</a>
</p>

<p align="center"><img src="docs/images/viewfinder.png" width="480" alt="The ShutterPad viewfinder at stage one, with a green focus frame and the shot counter still at zero"></p>

Press until the frame turns green and you hear the focus beep. Press a little deeper for the mechanical shutter sound and a tap under your fingertip. Hold there to fire a burst.

ShutterPad lives in your Mac menu bar. Open the viewfinder from the aperture icon, adjust the volume, and switch haptics on or off. Close the window to tuck it away.

## One press, three ways to shoot

| Mode | What happens at the second pressure stage |
| --- | --- |
| **Single** · 單張 | One click, even if you keep pressing. |
| **Three-shot** · 三連拍 | Up to three clicks. Ease off early to stop. |
| **Continuous** · 持續連拍 | About six clicks per second for as long as you hold. |

![Three-shot example. The first pressure stage locks focus. Holding the second stage triggers three shots. Releasing resets the shutter.](docs/images/pressure.svg)

Place the pointer inside the viewfinder before pressing. Release fully to start a new shot. Switching apps stops a burst. The interface is currently in Traditional Chinese. The preview above shows the app rendered with simulated pressure.

**Private by design.** The counter tracks simulated shots. ShutterPad never accesses your camera, saves photos, or monitors clicks in other apps. The synthesized sounds are inspired by the Sony α7 IV. ShutterPad is independent of Sony.

## Install

Requires **macOS 13 or later** on Apple silicon or Intel and a Force Touch trackpad. A compatible Magic Trackpad works too. Enable **Force Click and haptic feedback** in System Settings → Trackpad.

> **Beta signing status** — This build is ad-hoc signed and has not been notarized by Apple. Gatekeeper may block both the ZIP and Homebrew versions. You can [build locally](#build-locally) with Xcode Command Line Tools.

### Homebrew

```sh
brew tap shawn-t516/shutterpad https://github.com/shawn-t516/ShutterPad.git
brew install --cask shutterpad
open -a ShutterPad
```

Run the tap command once. The cask lives in this repository. If you installed from the retired tap, quit ShutterPad, run `brew uninstall --cask shutterpad` and `brew untap shawn-t516/shutterpad`, then use the commands above.

### Direct download

[Download the Universal Mac app](https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.1/ShutterPad.zip), unzip it, and drag **ShutterPad.app** to Applications. See the [release notes](https://github.com/shawn-t516/ShutterPad/releases/tag/v0.2.1) for the SHA-256 checksum.

### Build locally

```sh
git clone https://github.com/shawn-t516/ShutterPad.git
cd ShutterPad
./build.command
```

The script runs the tests, builds a Universal app, and opens it. Use `./build.command --package` to create `build/ShutterPad.zip` instead.
