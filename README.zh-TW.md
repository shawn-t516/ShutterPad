<p align="center"><img src="docs/images/shutterpad.svg" width="96" alt="ShutterPad 對焦環"></p>
<h1 align="center">ShutterPad</h1>
<p align="center"><strong>讓 MacBook 觸控板變成兩段式相機快門。</strong></p>
<p align="center"><a href="https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.4/ShutterPad.zip">下載 0.2.4 測試版</a> · <a href="#安裝測試版">Homebrew</a> · <a href="README.md">English</a></p>

<p align="center"><img src="docs/images/viewfinder.png" width="480" alt="模擬第一段按壓，取景框已變綠，快門計數仍為零"></p>

從選單列的光圈圖示打開取景框。輕按到第一段，綠框亮起，響起合焦提示音。再加一點力，就能聽見快門聲、感受指尖回饋。音量與觸覺回饋可以分別調整。關閉視窗後，ShutterPad 會留在選單列。

上圖以模擬壓力呈現 App 合焦時的畫面。音效靈感來自 Sony α7 IV，使用原型附帶的合成音效，無 Sony 原廠錄音或官方關聯。

預設只在取景區處理按壓。ShutterPad 不會存取相機、拍照或存圖。

## 三種拍攝模式

先調低音量。將游標移到取景區，按下第一段，確認只響一次對焦音。繼續加壓到第二段，依模式檢查計數。

| 模式 | 保持第二段一秒以上 |
| --- | --- |
| 單張 | 只拍一張 |
| 三連拍 | 最多三張，提早減壓就停 |
| 持續連拍 | 約每秒六張，減壓就停 |

![三連拍力度示意圖。第一段合焦，維持第二段連拍三張，放開重設。](docs/images/pressure.svg)

完全放開再開始下一次按壓。只有真正收到第二段壓力才會觸發快門，一般點擊或放開不會視為快門。試著在連拍時切換到其他 App，應立即停止。觸覺由 macOS 控制，實際強度與節奏取決於硬體及系統設定。

## 對焦綠框

合焦時會分析游標周圍 176 × 112 點區域的明暗對比，最多顯示八個動態對焦綠框；畫面單調或未啟用像素分析時，改顯示單一綠框。取景框內只分析自身畫面，不需要任何系統權限。

選單列的「**顯示對焦綠框**」為獨立開關，預設開啟並會記住設定。關閉時會一併取消「**跨 App 像素對焦**」並停止取樣，但不影響音效與觸覺回饋。

## 在其他 App 使用背景快門

從選單列的光圈圖示勾選「**背景快門（其他 App）**」，切換到其他 App 後重新按壓。即使隱藏取景框，仍會沿用原本的拍攝模式、音量與觸覺設定。取消勾選就會停止監聽，每次啟動時預設關閉。

建議先在空白處試按，因為原本 App 的點擊及用力長按功能仍會生效。只有實際收到第二段壓力才會觸發快門，一般點擊或放開不會觸發；其他 App 未必會提供第二段壓力事件，這時可能只聽到對焦音。重新開啟選單時，狀態列會顯示上次背景按壓為「**僅收到點擊**」、「**第一段**」或「**第二段**」。

若要在其他 App 上啟用多點動態綠框，請在開啟背景快門後另外勾選「**跨 App 像素對焦**」（預設關閉，僅支援 macOS 14 以上）。此功能需要 macOS「**螢幕錄製**」權限；若系統要求授權後重新啟動 App，重開後請再次勾選。未授權時仍會顯示單一綠框。

啟用背景快門時，ShutterPad 會接收其他 App 的壓力與主按鍵事件，並在對焦當下讀取游標位置以定位綠框。啟用「跨 App 像素對焦」後，也只會在對焦當下於本機分析游標周圍 176 × 112 點區域，不會儲存或上傳任何截圖；不讀取鍵盤、不儲存輸入事件，也不會存取相機或存圖。

## 安裝測試版

需要 macOS 13 或更新版本（跨 App 像素對焦需 macOS 14 以上）、Apple Silicon 或 Intel Mac，以及支援 Force Touch 的內建觸控板或 Magic Trackpad。請在系統設定的「觸控式軌跡板」開啟「用力長按和觸覺回饋」。

[下載 ShutterPad 0.2.4](https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.4/ShutterPad.zip) 後解壓縮，將 ShutterPad.app 拖到「應用程式」。也可以透過專案的 Homebrew tap 安裝。

```sh
brew tap shawn-t516/shutterpad https://github.com/shawn-t516/ShutterPad.git
brew install --cask shutterpad
open -a ShutterPad
```

首次安裝才需要執行 `brew tap`。Cask 與原始碼在同一個 repo。若已安裝舊版獨立 tap，先結束舊版，執行 `brew uninstall --cask shutterpad` 和 `brew untap shawn-t516/shutterpad`，再照上方指令重新安裝。

直接下載與 Homebrew 安裝的是同一份 App，已用 Developer ID 簽署、通過 Apple 公證，並隨附公證票證。

## 從原始碼建置

```sh
git clone https://github.com/shawn-t516/ShutterPad.git
cd ShutterPad
./build.command
```

需要 Xcode Command Line Tools。腳本先跑測試，再編譯並開啟 Universal App。改用 `./build.command --package` 可產生 `build/ShutterPad.zip`。

### 測試 0.2.5 開發版

上方下載與 Homebrew 仍提供 0.2.4。開發版的背景取景範圍涵蓋游標所在的整個螢幕，點擊與拖曳仍交給原 App。取樣範圍維持 176 × 112 點，沿著游標附近同一處邊緣顯示最多八個相鄰的 7 點小方框。畫面平坦或無法取樣時只顯示一個小框。

按壓後打開選單查看「**上次背景按壓**」。「**第一段（僅單段）**」代表前景控制項回報單段壓力模式。只有「**第一段**」則代表這次最高只收到第一段。「**第二段（僅結束事件）**」代表放開或取消時才收到第二段，不會觸發快門。「**快門 1 次**」表示程式已觸發一次快門，實際聲音與震感仍需確認。關閉背景快門會清除這筆記憶體中的摘要。
