<p align="center"><img src="docs/images/shutterpad.svg" width="70" alt=""></p>
<h1 align="center">ShutterPad</h1>
<p align="center"><strong>Sony A74 聲音版</strong><br>
把 Mac 觸控板變成兩段式快門。輕按合焦，再加壓就能聽見快門聲。</p>

<p align="center"><a href="https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.6/ShutterPad.zip"><strong>↓ 下載 Mac 版</strong></a> &nbsp; · &nbsp; <a href="#homebrew">Homebrew</a> &nbsp; · &nbsp; <a href="README.md">English</a></p>

<p align="center"><img src="docs/images/a74-edition.webp" width="1040" alt="一道聲波從 Mac 觸控板的綠色對焦點延伸到相機鏡頭。"></p>

<p align="center"><a href="https://github.com/shawn-t516/ShutterPad/releases/tag/v0.2.6">0.2.6 · 建置 13</a> &nbsp;·&nbsp; macOS 13 以上 &nbsp;·&nbsp; Force Touch &nbsp;·&nbsp; 已通過 Apple 公證</p>

## 靈感來自兩個聲音

我很喜歡 **Sony α7 IV** 合焦時那一聲短促的「嗶」，還有緊接著按下快門的「喀嚓」聲。想在 Mac 上用一根手指重現這個節奏，於是做了 ShutterPad。

0.2.6 的兩個聲音都錄自 Sony α7 IV 實機。半按時會聽到 120 毫秒的雙嗶合焦音，再深按就能聽到 156 毫秒的完整機械快門聲，指尖也會感受到觸控板震動。點下方波形就能試聽。

<p align="center"><a href="https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/Sounds/focus.wav"><img src="docs/images/focus-wave-zh.svg" width="49%" alt="試聽合焦提示音，120 毫秒"></a> <a href="https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/Sounds/shutter.wav"><img src="docs/images/shutter-wave-zh.svg" width="49%" alt="試聽快門聲，156 毫秒"></a></p>

ShutterPad 模擬相機快門的手感，不會開啟相機或拍照。你可以分別調整音量、觸覺回饋和對焦綠框。

## 試試半按快門

從選單列的光圈圖示打開取景框。把游標移到框內，用單指輕按到綠框亮起。聽見合焦提示音後，手指不用抬起，再加一點力就能觸發快門。完全放開後就能再拍一次。

| 拍攝模式 | 按住第二段時 |
| :--- | :--- |
| <img src="docs/images/single.svg" width="25" alt=""> **單張** | 每次深按只響一次。 |
| <img src="docs/images/triple.svg" width="25" alt=""> **三連拍** | 按住拍三張，提早減輕力道就會停止。 |
| <img src="docs/images/continuous.svg" width="25" alt=""> **持續連拍** | 每秒約六次，減輕力道就會停止。 |

![三連拍範例。第一段合焦，按住第二段連拍三張，放開後重設。](docs/images/pressure-zh.svg)

## 把整個螢幕當成取景框

從選單列勾選「**背景執行**」，切到其他 App 就能按快門，隱藏取景框也一樣。點擊和拖曳仍會交給原本的 App，建議先在空白處試按。取消勾選後，只有取景框內能觸發快門。每次啟動時預設關閉。

![背景對焦示意圖。游標移到帆船旁，八個綠框沿著桅杆排列。](docs/images/background-focus.svg)

*這張插圖裡，ShutterPad 的對焦演算法選出了桅杆旁的八個位置。勾選「跨 App 像素對焦」後，就能在其他 App 的圖片上試試看。*

## 安裝

[下載 ShutterPad 0.2.6](https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.6/ShutterPad.zip)，解壓縮後把 **ShutterPad.app** 拖到「應用程式」。請在「系統設定 → 觸控式軌跡板」開啟「用力長按和觸覺回饋」。App 介面為繁體中文。

### Homebrew

```sh
brew tap shawn-t516/shutterpad https://github.com/shawn-t516/ShutterPad.git
brew install --cask shutterpad
open -a ShutterPad
```

使用 0.2.5 時，從選單列點「**檢查更新…**」即可升級。若先前手動下載 0.2.4 或更早版本，請先安裝一次 0.2.6，即可使用內建更新功能。透過 Homebrew 安裝的使用者可執行 `brew update && brew upgrade --cask shutterpad`。

### 已實測機型

| 硬體 | 系統 | 實測結果 |
| --- | --- | --- |
| [MacBook Air，13 吋，M3，2024 年](https://support.apple.com/zh-tw/102869) · Mac15,12 · 內建 Force Touch 觸控板 | macOS 27.3（26C62） | **0.2.6（13）** 兩個試聽按鈕都能播放新的實機錄音。<br>**0.2.5（12）** 切到其他 App 後，已確認聽到對焦聲和快門聲。 |

Universal 版本可在 macOS 13 以上的 Apple 晶片與 Intel Mac 上執行。背景力度偵測已在上述機型校準，其他 MacBook 與外接 Magic Trackpad 尚待實測。

<details>
<summary><strong>為什麼有時只聽到合焦提示音？</strong></summary>

部分 App 會傳送點擊事件，卻不提供第二段壓力。使用內建 Force Touch 觸控板時，ShutterPad 也能透過 macOS 的非公開介面 MultitouchSupport 讀取實際力度。選單會分別顯示「觸控板深按」或原生「第二段」。這個介面可能隨系統更新而改變。無法使用時，快門仍依靠原生壓力事件。可以回到取景框內用同樣力道試按，再對照選單的「上次背景按壓」。

</details>

<details>
<summary><strong>ShutterPad 會讀取哪些資料？</strong></summary>

「背景執行」會偵測壓力、滑鼠主按鈕和游標位置，不讀取鍵盤輸入。取消勾選就會停止全域與觸控板監聽。

「跨 App 像素對焦」需要 macOS 14 以上及螢幕錄製權限。合焦時只在本機分析游標周圍 176 × 112 點的區域，不儲存或上傳畫面。未授權時仍有單框提示，音效與觸覺回饋可獨立使用。

</details>

<details>
<summary><strong>如何查看版本與更新？</strong></summary>

「**關於 ShutterPad**」會顯示版本及建置編號。「**檢查更新…**」可立即查詢新版。「**自動偵測更新**」每天檢查一次。「**自動更新**」還會下載已簽署的版本，並在結束 App 時安裝。兩個自動選項預設關閉，更新時會讀取[已簽署的 Sparkle 更新清單](https://raw.githubusercontent.com/shawn-t516/ShutterPad/main/appcast.xml)。

</details>

<details>
<summary><strong>從原始碼建置，或從舊版 Homebrew tap 移轉</strong></summary>

安裝 Xcode Command Line Tools 後，執行下列指令。

```sh
git clone https://github.com/shawn-t516/ShutterPad.git
cd ShutterPad
./build.command
```

腳本會執行測試，編譯並開啟 Universal App。改用 `./build.command --package` 可產生 `build/ShutterPad.zip`。首次建置時會下載 Sparkle 2.11.0 並核對 SHA-256。

若已從舊版獨立 tap 安裝，請結束 ShutterPad，執行 `brew uninstall --cask shutterpad` 和 `brew untap shawn-t516/shutterpad`，再照上方 Homebrew 步驟安裝。

</details>

[版本紀錄](https://github.com/shawn-t516/ShutterPad/releases) · [回報問題](https://github.com/shawn-t516/ShutterPad/issues)

ShutterPad 為獨立開發的作品，與 Sony 無贊助或代言關係。
