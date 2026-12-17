<p align="center"><img src="docs/images/shutterpad.svg" width="76" alt=""></p>
<h1 align="center">ShutterPad</h1>
<p align="center"><strong>把 Mac 觸控板變成相機的兩段式快門。</strong><br>
輕按合焦，再加壓就能聽見快門聲、感受指尖回饋。</p>

<p align="center"><a href="https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.4/ShutterPad.zip"><strong>↓ 下載 Mac 版</strong></a> &nbsp; · &nbsp; <a href="#homebrew">Homebrew</a> &nbsp; · &nbsp; <a href="README.md">English</a></p>

<p align="center"><img src="docs/images/shutterpad-mac.webp" width="1040" alt="左側是 Force Touch 觸控板按壓示意，右側取景框在模擬第一段按壓時亮起綠框，快門計數仍為零。"></p>

<p align="center"><a href="https://github.com/shawn-t516/ShutterPad/releases/tag/v0.2.4">0.2.4 測試版</a> &nbsp;·&nbsp; macOS 13 以上 &nbsp;·&nbsp; Force Touch</p>

## 第一次按快門

從選單列的光圈圖示打開取景框。把游標移到框內，輕按到綠框亮起，就會聽見[合焦提示音](https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/Sounds/focus.wav)。手指不用抬起，再加一點力，就能聽到[快門聲](https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/Sounds/shutter.wav)。完全放開後就能再拍一次。

ShutterPad 模擬相機快門的手感，不會開啟相機或拍照。介面使用繁體中文，音量、觸覺回饋和對焦綠框都能各自調整。

| 拍攝模式 | 按住第二段時 |
| --- | --- |
| **單張** | 每次按壓只響一次。 |
| **三連拍** | 最多響三次，提早減輕力道就會停止。 |
| **持續連拍** | 每秒約六次，減輕力道就會停止。 |

![三連拍力度示意。第一段合焦，按住第二段連拍三次，完全放開後重設。](docs/images/pressure.svg)

## 安裝

[下載已簽署並通過 Apple 公證的 Mac 版](https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.4/ShutterPad.zip)，解壓縮後把 **ShutterPad.app** 拖到「應用程式」。支援 Apple 晶片和 Intel Mac。請使用支援 Force Touch 的 MacBook 觸控板或 Magic Trackpad，並在「系統設定 → 觸控式軌跡板」開啟「用力長按和觸覺回饋」。

### Homebrew

```sh
brew tap shawn-t516/shutterpad https://github.com/shawn-t516/ShutterPad.git
brew install --cask shutterpad
open -a ShutterPad
```

## 在其他 App 按快門

使用 **0.2.4** 時，從選單列勾選「**背景快門（其他 App）**」，再切換到其他 App。點擊和拖曳仍會交給原本的 App，建議先在空白處試按。取消勾選就會停止偵測，每次啟動時預設關閉。

<details>
<summary><strong>為什麼有時只聽到合焦提示音？</strong></summary>

游標下方的控制項可能只提供第一段壓力。打開選單查看上次背景按壓的段數，再回到取景框內用同樣力道試按。只有收到第二段壓力才會觸發快門，一般點擊、停在第一段或放開都不會觸發。

</details>

<details>
<summary><strong>ShutterPad 會讀取哪些資料？</strong></summary>

取景框只分析自己的畫面。開啟背景功能後，ShutterPad 會偵測壓力、滑鼠主按鈕和游標位置，不讀取鍵盤輸入。

想在其他 App 顯示最多八個對焦綠框，可在 macOS 14 以上勾選「**跨 App 像素對焦**」並允許螢幕錄製。合焦時只在本機分析游標周圍 176 × 112 點的區域，不儲存或上傳畫面。未授權時仍有單框提示。關閉「**顯示對焦綠框**」也會停止取樣。

</details>

<details>
<summary><strong>0.2.5 有什麼新功能？</strong> · 開發中</summary>

勾選「**背景執行**」，游標所在的整個螢幕都能按快門，取景框開著也一樣。取消勾選後，仍可在取景框內操作。

本機測試版（建置 12）可在內建 Force Touch 觸控板上用單指按下對焦，再加壓拍攝。選單的「觸控板深按」表示依實測力度觸發，「第二段」表示 macOS 送出原生段數。力度偵測使用非公開的 MultitouchSupport 介面，目前只在一台 Mac 上校準。介面不可用時，其他 App 若未送出第二段，可能只會聽到對焦聲。

「**關於 ShutterPad**」會顯示版本和建置編號。「**檢查更新…**」可立即查詢新版。「**自動偵測更新**」每天檢查一次。「**自動更新**」還會下載已簽署的更新，並在結束 App 時安裝。兩個自動選項預設關閉。檢查更新時，App 會從 GitHub 讀取[已簽署的更新清單](https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/appcast.xml)。目前可下載的 0.2.4 測試版尚未內建更新功能。

</details>

<details>
<summary><strong>從原始碼建置，或從舊版 Homebrew tap 移轉</strong></summary>

安裝 Xcode Command Line Tools 後，執行下列指令。

```sh
git clone https://github.com/shawn-t516/ShutterPad.git
cd ShutterPad
./build.command
```

腳本會執行測試，編譯並開啟 Universal App。改用 `./build.command --package` 可產生 `build/ShutterPad.zip`。0.2.5 原始碼首次建置時會下載 Sparkle 2.11.0 並核對 SHA-256。

若已從舊版獨立 tap 安裝，請結束 ShutterPad，執行 `brew uninstall --cask shutterpad` 和 `brew untap shawn-t516/shutterpad`，再照上方 Homebrew 步驟安裝。

</details>

[版本紀錄](https://github.com/shawn-t516/ShutterPad/releases) · [回報問題](https://github.com/shawn-t516/ShutterPad/issues)

合成音效的靈感來自 Sony α7 IV。ShutterPad 為獨立開發，與 Sony 無關。
