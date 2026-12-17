<p align="center"><img src="docs/images/shutterpad.svg" width="76" alt=""></p>
<h1 align="center">ShutterPad</h1>
<p align="center"><strong>Turn your Mac trackpad into a two-stage camera shutter.</strong><br>
Half-press to focus. Press deeper to feel the shutter.</p>

<p align="center"><a href="https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.4/ShutterPad.zip"><strong>↓ Download</strong></a> &nbsp; · &nbsp; <a href="#homebrew">Homebrew</a> &nbsp; · &nbsp; <a href="README.zh-TW.md">繁體中文</a></p>

<p align="center"><img src="docs/images/shutterpad-mac.webp" width="1040" alt="An illustrated Force Touch trackpad beside ShutterPad’s viewfinder. The green square shows focus at stage one. The shot counter is still zero."></p>

<p align="center"><a href="https://github.com/shawn-t516/ShutterPad/releases/tag/v0.2.4">0.2.4 beta</a> &nbsp;·&nbsp; macOS 13+ &nbsp;·&nbsp; Force Touch</p>

## Try your first press

Open ShutterPad from the aperture icon in the menu bar. Move the pointer inside the viewfinder and press until the green square lights up. You'll hear the [focus beep](https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/Sounds/focus.wav). Keep your finger down and press a little deeper for the [shutter sound](https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/Sounds/shutter.wav). Lift your finger to reset.

ShutterPad simulates a camera shutter. It never opens your camera or takes a photo. The controls are in Traditional Chinese. You can adjust the volume, haptics and green focus squares independently.

| Choose a mode | Hold the second stage |
| --- | --- |
| **Single** · 單張 | One shutter click per press. |
| **Three-shot** · 三連拍 | Up to three clicks. Ease off to stop early. |
| **Continuous** · 持續連拍 | About six clicks a second until you ease off. |

![Three-shot mode. Hold at the first pressure stage to focus, then at the second for three clicks. Release to reset.](docs/images/pressure.svg)

## Install

[Download the signed and notarized Mac app](https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.4/ShutterPad.zip), unzip it and drag **ShutterPad.app** to **Applications**. It runs on Apple silicon and Intel Macs with a Force Touch trackpad, including compatible Magic Trackpads. In **System Settings → Trackpad**, turn on **Force Click and haptic feedback**.

### Homebrew

```sh
brew tap shawn-t516/shutterpad https://github.com/shawn-t516/ShutterPad.git
brew install --cask shutterpad
open -a ShutterPad
```

## Beyond the viewfinder

In **0.2.4**, choose **背景快門（其他 App）** from the menu bar, then switch to another app. Try an empty area first. Your clicks and drags still go to that app. Uncheck the item to stop listening. Background input starts off each time you launch ShutterPad.

<details>
<summary><strong>Why do I sometimes hear only the focus beep?</strong></summary>

The control under the pointer may send only the first pressure stage. Check the last background press in the menu, then try the same gesture inside ShutterPad. Only a second pressure stage fires the shutter. A click, a long hold at stage one or a release won't fire it.

</details>

<details>
<summary><strong>What can ShutterPad see?</strong></summary>

The viewfinder analyzes its own content. In the background, ShutterPad observes pressure, the primary mouse button and the pointer position. It never reads keystrokes.

For up to eight green focus squares in other apps, enable **跨 App 像素對焦** on macOS 14 or later and grant Screen Recording access. During focus, ShutterPad analyzes only a 176 × 112 point area around the pointer locally. It saves and uploads no screenshots. Without access you still get a single square. Switching off **顯示對焦綠框** also turns off sampling.

</details>

<details>
<summary><strong>What's changing in 0.2.5?</strong> · In development</summary>

**背景執行** is a single switch for the entire display under your pointer, even with the viewfinder open. Turn it off to use the viewfinder alone.

Local test build 12 adds single-finger pressure sensing for the built-in Force Touch trackpad. Press to focus, then press deeper to shoot. The menu distinguishes a measured deep press (**觸控板深按**) from a native second stage (**第二段**). The sensor uses the private MultitouchSupport framework and has been calibrated on one Mac. If the framework is unavailable and the other app sends no second stage, you may hear only the focus tone.

**關於 ShutterPad** shows the version and build. **檢查更新…** checks for a new version. **自動偵測更新** checks daily, and **自動更新** also downloads and installs signed updates on quit. Both options start off. Update checks use the [signed update feed](https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/appcast.xml) on GitHub. The 0.2.4 beta does not include the updater.

</details>

<details>
<summary><strong>Build from source or migrate an older tap</strong></summary>

With Xcode Command Line Tools installed, run the following commands.

```sh
git clone https://github.com/shawn-t516/ShutterPad.git
cd ShutterPad
./build.command
```

The script runs tests, builds a Universal app and opens it. Use `./build.command --package` to create `build/ShutterPad.zip`. The 0.2.5 source build downloads Sparkle 2.11.0 once and verifies its SHA-256 digest.

If you installed from the retired standalone tap, quit ShutterPad, run `brew uninstall --cask shutterpad` and `brew untap shawn-t516/shutterpad`, then follow the Homebrew instructions above.

</details>

[Release notes](https://github.com/shawn-t516/ShutterPad/releases) · [Report an issue](https://github.com/shawn-t516/ShutterPad/issues)

The synthesized sounds take inspiration from the Sony α7 IV. ShutterPad is independent of Sony.
