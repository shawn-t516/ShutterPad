# ShutterPad

把 MacBook 的 Force Touch 觸控板當作兩段式快門。從選單列打開深色取景框，第一段合焦，第二段釋放快門。靈感來自 Sony α7 IV，使用原型附帶的合成音效，無 Sony 原廠錄音或官方關聯。

只在取景區處理按壓。沒有相機存取、拍照、存圖或全域輸入監聽。

## 安裝測試版

需要 macOS 13 或更新版本、Apple Silicon 或 Intel Mac，以及支援 Force Touch 的內建觸控板或 Magic Trackpad。請在系統設定的「觸控式軌跡板」開啟「用力長按和觸覺回饋」。

[下載 ShutterPad 0.2.1](https://github.com/shawn-t516/ShutterPad/releases/download/v0.2.1/ShutterPad.zip) 後解壓縮，將 ShutterPad.app 拖到「應用程式」。也可以透過專案的 Homebrew tap 安裝。

```sh
brew tap shawn-t516/shutterpad https://github.com/shawn-t516/ShutterPad.git
brew install --cask shutterpad
open -a ShutterPad
```

首次安裝才需要執行 `brew tap`。Cask 與原始碼在同一個 repo。若已安裝舊版獨立 tap，先執行 `brew untap --force shawn-t516/shutterpad`，再用上方網址重新 tap，並執行 `brew upgrade --cask shutterpad`。

此測試版使用 ad-hoc 簽署，未經 Apple 公證。macOS 可能阻擋下載版或 Homebrew 安裝版啟動。可在本機從原始碼建置。

```sh
git clone https://github.com/shawn-t516/ShutterPad.git
cd ShutterPad
./build.command
```

需要 Xcode Command Line Tools。腳本先跑測試，再編譯並開啟 Universal App。改用 `./build.command --package` 可產生 `build/ShutterPad.zip`。

## 試按

先調低音量。將游標移到取景區，按下第一段，確認只響一次對焦音。繼續加壓到第二段，依模式檢查計數。

| 模式 | 保持第二段一秒以上 |
| --- | --- |
| 單張 | 只拍一張 |
| 三連拍 | 最多三張，提早減壓就停 |
| 持續連拍 | 約每秒六張，減壓就停 |

完全放開再開始下一次按壓。試著在連拍時切換到其他 App，應立即停止。觸覺由 macOS 控制，實際強度與節奏取決於硬體及系統設定。
