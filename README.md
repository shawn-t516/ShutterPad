<p align="center"><img src="docs/images/shutterpad.svg" width="96" alt="ShutterPad focus ring"></p>
<h1 align="center">ShutterPad</h1>
<p align="center"><strong>Turn your MacBook trackpad into a two-stage camera shutter.</strong></p>
<p align="center">
  <a href="https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.4/ShutterPad.zip">Download 0.2.4 beta</a> ·
  <a href="#install">Homebrew</a> ·
  <a href="README.zh-TW.md">繁體中文</a>
</p>

<p align="center"><img src="docs/images/viewfinder.png" width="480" alt="The ShutterPad viewfinder at stage one, with a green focus frame and the shot counter still at zero"></p>

Press until the frame turns green and you hear the focus beep. Press a little deeper for the mechanical shutter sound and a tap under your fingertip. Hold there to fire a burst.

ShutterPad lives in your Mac menu bar. Open the viewfinder from the aperture icon, adjust the volume, and switch haptics or the green focus overlay on or off. Close the window to tuck it away.

## One press, three ways to shoot

| Mode | What happens at the second pressure stage |
| --- | --- |
| **Single** · 單張 | One click, even if you keep pressing. |
| **Three-shot** · 三連拍 | Up to three clicks. Ease off early to stop. |
| **Continuous** · 持續連拍 | About six clicks per second for as long as you hold. |

![Three-shot example. The first pressure stage locks focus. Holding the second stage triggers three shots. Releasing resets the shutter.](docs/images/pressure.svg)

Place the pointer inside the viewfinder before pressing. Only an actual second pressure stage fires the shutter—a normal click or release never triggers it. Release fully to start a new shot. Switching apps stops the current burst. The interface is currently in Traditional Chinese. The preview above shows the app rendered with simulated pressure.

### Focus overlay

At focus, ShutterPad analyzes local contrast in a 176 × 112 point neighborhood around the pointer and places up to eight dynamic green squares. Plain scenes, or sessions without screen analysis enabled, show a single green square. Inside the viewfinder, it analyzes its own content with no permissions required.

Toggle **顯示對焦綠框** from the menu bar at any time. It defaults to on and remembers your setting. Turning it off clears **跨 App 像素對焦** and stops sampling, while audio and haptics remain unaffected.

### Use the shutter in other apps

Choose **背景快門（其他 App）** from the menu bar aperture icon. The switch starts off each time you launch ShutterPad. Turn it on, switch to another app, and press again. You can hide the viewfinder. The same shooting mode, volume and haptics settings apply. Choose the item again to stop listening.

Try a blank area first. The foreground app still handles your click or Force Click. Only an actual second pressure stage fires the shutter—other apps may not provide stage 2 events, so you may hear only the focus beep. Reopen the menu to see the last background press status (**僅收到點擊**, **第一段**, or **第二段**). Haptic feedback depends on the trackpad and system settings.

For multi-point green squares over other apps, separately enable **跨 App 像素對焦** (off by default, **macOS 14 or later**). It requires macOS **Screen Recording** permission; if macOS requires a restart after granting access, re-enable the option afterward. Without permission, a single green square is shown.

**Privacy.** With background shutter on, ShutterPad observes pressure and primary button events from other apps, and reads the current pointer position while focusing to place the focus overlay. When **跨 App 像素對焦** is enabled, only the 176 × 112 point region around the pointer is processed locally during focus—no screenshots are saved or uploaded. ShutterPad does not read keystrokes, save input events, access your camera, or save photos. The synthesized sounds are inspired by the Sony α7 IV. ShutterPad is independent of Sony.

## Install

Requires **macOS 13 or later** on Apple silicon or Intel and a Force Touch trackpad (**macOS 14 or later** for **跨 App 像素對焦**). A compatible Magic Trackpad works too. Enable **Force Click and haptic feedback** in System Settings → Trackpad.

The direct download and Homebrew cask use the same Developer ID–signed app. Apple has notarized it, and the app includes the notarization ticket.

### Homebrew

```sh
brew tap shawn-t516/shutterpad https://github.com/shawn-t516/ShutterPad.git
brew install --cask shutterpad
open -a ShutterPad
```

Run the tap command once. The cask lives in this repository. If you installed from the retired tap, quit ShutterPad, run `brew uninstall --cask shutterpad` and `brew untap shawn-t516/shutterpad`, then use the commands above.

### Direct download

[Download the Universal Mac app](https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.4/ShutterPad.zip), unzip it, and drag **ShutterPad.app** to Applications. See the [release notes](https://github.com/shawn-t516/ShutterPad/releases/tag/v0.2.4) for the SHA-256 checksum.

### Build locally

```sh
git clone https://github.com/shawn-t516/ShutterPad.git
cd ShutterPad
./build.command
```

The script runs the tests, builds a Universal app, and opens it. Use `./build.command --package` to create `build/ShutterPad.zip` instead.

### Testing the 0.2.5 source build

The download and Homebrew links above still point to 0.2.4. In the development build, the focus overlay spans the display under the pointer and lets clicks and drags pass through. It uses the same 176 × 112 point sample to group up to eight adjacent 7-point squares around one nearby edge. A plain area or an unavailable sample shows one small square.

After a press, check **上次背景按壓** in the menu. **第一段（僅單段）** means the foreground control reported a single-stage pressure behavior. **第一段** alone means only the first stage arrived. **第二段（僅結束事件）** means stage two appeared only on end or cancellation, which cannot fire the shutter. **快門 1 次** counts one shutter trigger. It cannot confirm audible sound or physical feedback. Turning off background shutter clears this in-memory summary.
