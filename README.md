<p align="center"><img src="docs/images/shutterpad.svg" width="96" alt="ShutterPad focus ring"></p>
<h1 align="center">ShutterPad</h1>
<p align="center"><strong>Turn your MacBook trackpad into a two-stage camera shutter.</strong></p>
<p align="center">
  <a href="https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.3/ShutterPad.zip">Download 0.2.3 beta</a> ·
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

Place the pointer inside the viewfinder before pressing. Release fully to start a new shot. Switching apps stops the current burst. The interface is currently in Traditional Chinese. The preview above shows the app rendered with simulated pressure.

### Use the shutter in other apps

Choose **背景快門（其他 App）** from the menu bar aperture icon. The switch starts off each time you launch ShutterPad. Turn it on, switch to another app, and press again. You can hide the viewfinder. The same shooting mode, volume and haptics settings apply. Choose the item again to stop listening.

Try a blank area first. The foreground app still handles your click or Force Click. If macOS reports a pressure-capable click without a second pressure stage, you may hear only the focus beep. Haptic feedback depends on the trackpad and system settings.

**Privacy.** With background shutter on, ShutterPad observes pressure and primary button events from other apps. It does not read keystrokes, record pointer positions, or save input events. It never accesses your camera or saves photos. The synthesized sounds are inspired by the Sony α7 IV. ShutterPad is independent of Sony.

## Install

Requires **macOS 13 or later** on Apple silicon or Intel and a Force Touch trackpad. A compatible Magic Trackpad works too. Enable **Force Click and haptic feedback** in System Settings → Trackpad.

The direct download and Homebrew cask use the same Developer ID–signed app. Apple has notarized it, and the app includes the notarization ticket.

### Homebrew

```sh
brew tap shawn-t516/shutterpad https://github.com/shawn-t516/ShutterPad.git
brew install --cask shutterpad
open -a ShutterPad
```

Run the tap command once. The cask lives in this repository. If you installed from the retired tap, quit ShutterPad, run `brew uninstall --cask shutterpad` and `brew untap shawn-t516/shutterpad`, then use the commands above.

### Direct download

[Download the Universal Mac app](https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.3/ShutterPad.zip), unzip it, and drag **ShutterPad.app** to Applications. See the [release notes](https://github.com/shawn-t516/ShutterPad/releases/tag/v0.2.3) for the SHA-256 checksum.

### Build locally

```sh
git clone https://github.com/shawn-t516/ShutterPad.git
cd ShutterPad
./build.command
```

The script runs the tests, builds a Universal app, and opens it. Use `./build.command --package` to create `build/ShutterPad.zip` instead.
