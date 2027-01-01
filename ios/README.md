# Live Subtitles（iOS 原生 App）

把外放播放的影片聲音即時變成字幕的 iPhone App。用麥克風聽喇叭播出的聲音，畫面上只顯示最新一到兩行滾動字幕，下方保留附時間戳的完整 transcript，可以複製或匯出成 `.srt` 字幕檔。

這是網頁版 Live Subtitles 的原生 SwiftUI 版本，使用 iOS 的 Speech framework（`SFSpeechRecognizer`）加 `AVAudioEngine`。

## 功能

- 即時字幕：只顯示最新 1–2 行，尚未定稿的 interim 文字以黃色斜體顯示，定稿後變白色
- 兩種聆聽模式：**影片**（聽喇叭外放）和**對話**（聽面前的人，含靈敏度調整），聆聽中可切換
- 麥克風選擇：可選內建麥克風、有線耳機、無線領夾麥克風接收器、藍牙裝置等外接麥克風
- 語言選擇：English、繁體中文、한국어、日本語、简体中文、Español、Français、Deutsch（聆聽中也可以切換）
- 字幕大小 slider、麥克風音量表（audio level meter）
- 狀態列：聆聽狀態、自動重啟次數、上次聽到聲音的時間
- Transcript：每句附時間戳，可複製全文、匯出 SRT（每段最多兩行）、清除
- 聆聽時螢幕保持常亮
- 辨識 session 結束（停頓或一句講完）時會自動在約 100ms 內重啟，未講完的半句會先存進 transcript，不會遺失；連續快速失敗時會自動退避（backoff）
- 來電中斷、耳機插拔等音訊裝置變更會自動恢復

## 聆聽模式：影片 vs 對話

畫面上方的「影片／對話」切換，兩種情境需要的音訊處理剛好相反：

- **影片模式**（預設）：聽喇叭外放的影片聲音。系統的回音消除／降噪／自動增益全部關閉，避免把喇叭聲音當噪音壓掉；影片也能繼續播放。用法：iPhone 靠近喇叭、音量開大。
- **對話模式**：聽面前的人說話（例如跟店員溝通）。打開系統的人聲處理（回音消除、降噪、自動增益），再加上軟體增益把遠一點的人聲放大。**靈敏度** slider（1x–6x，預設 3x）控制放大倍率：對方聲音小就調高，環境太吵或聲音破掉就調低。用法：手機拿在手上、麥克風孔（手機底部）朝向對方，距離一公尺內效果最好，不要放在口袋或桌上。注意對話模式可能會把其他 App 的聲音壓小（ducking），這是正常的。

聆聽中切換模式會自動以新設定重新開始辨識，transcript 會保留。

## 外接麥克風

「麥克風」選單可以選擇輸入裝置，預設是「系統預設」。接上外接麥克風後它會出現在清單裡，選了之後聆聽中也會自動切換過去；中途拔掉會自動回到系統預設並繼續辨識。常見選擇：

- **無線領夾麥克風**（接收器插 USB-C 或 Lightning）：對話模式效果最好。把麥克風夾在自己身上朝向對方，或在對方同意下靠近對方，收音距離立刻拉近很多。
- **有線耳機**（EarPods 等）：麥克風在線控上，拿在手上朝向對方即可。
- **藍牙耳機／AirPods**：可以選，但 AirPods 的麥克風是設計來收配戴者自己的聲音，對面前的人效果有限；跟店員對話時，領夾麥克風朝向對方會好得多。

## 限制（重要）

- **只能用麥克風**：iOS 不允許任何 App 直接擷取其他 App（YouTube、Netflix 等）的聲音，所以影片聲音必須外放，讓麥克風聽得到。戴耳機看影片時麥克風聽不到聲音，不會有字幕。
- **最好用另一台裝置播影片**：例如筆電或電視播影片、iPhone 放在喇叭附近看字幕。如果影片和字幕在同一支 iPhone 上，切換 App 到背景後辨識可能會被系統停掉；用 Picture in Picture 讓影片浮在字幕 App 上方是可行的用法。
- **隱私**：語音辨識預設可能把音訊送到 Apple 的伺服器處理。若該語言支援裝置端辨識，可以打開「優先使用裝置端辨識」開關，音訊就不離開手機（準確度和語言支援可能較差）。Transcript 只存在 App 畫面上，不會自動上傳或保存，關閉 App 就消失，請記得先複製或匯出。
- 辨識品質取決於音量、距離和環境噪音。把 iPhone 靠近喇叭、音量開大一點，效果最好。

## 安裝到 iPhone（一步一步）

你需要：一台 Mac（已安裝 Xcode）、一支 iPhone（iOS 17 或以上）、傳輸線（第一次建議用線連接，之後可用 Wi-Fi）。

1. 解壓縮 `live-subtitles-ios.zip`，打開資料夾裡的 `LiveSubtitles.xcodeproj`（雙擊即可，Xcode 會開啟專案）。
2. 在 Xcode 左側檔案列表最上方點藍色的 **LiveSubtitles** 專案圖示。
3. 在中間上方確認選的是 **TARGETS > LiveSubtitles**，然後點 **Signing & Capabilities** 分頁。
4. **Team** 下拉選單選你的 **Personal Team**（顯示為你的名字，後面有 `(Personal Team)`）。
   - 如果下拉選單是空的：先到 Xcode 選單 **Xcode > Settings > Accounts**，按左下角 `+` 登入你的 Apple ID，登入後 Personal Team 就會出現。
   - `Automatically manage signing` 保持勾選。Bundle Identifier 是 `com.chuantungcheng.LiveSubtitles`，一般不用改（若出現衝突錯誤，見下方疑難排解）。
5. 用傳輸線把 iPhone 接上 Mac。iPhone 若跳出「信任這部電腦？」，點 **信任** 並輸入密碼。
6. 若 iPhone 跳出需要開啟 Developer Mode：到 iPhone **設定 > 隱私權與安全性 > 開發者模式**，打開開關，依指示重新啟動 iPhone，開機後確認開啟。然後回到 Xcode。
7. 在 Xcode 視窗上方中間的裝置選單（預設可能顯示某個模擬器），改選你的 **iPhone**（名稱會出現在清單最上方）。
8. 按左上角的 **Run**（▶ 三角形按鈕），或按 `Cmd + R`。Xcode 會編譯並把 App 安裝到 iPhone，第一次可能需要幾分鐘。
9. App 在 iPhone 上開啟後，按 **開始**，依序允許 **語音辨識** 和 **麥克風** 兩個權限（兩個都要允許）。
10. 播放影片（外放），字幕應該開始出現。先用英文影片、語言選 English 測試最容易確認成功。

之後每次要用，直接在 iPhone 主畫面點 Live Subtitles icon 即可，不需要接 Mac（但注意下面的 7 天限制）。

## 免費 Apple ID 的 7 天限制

用免費 Apple ID（Personal Team）安裝的 App，簽署效期只有 **7 天**。過期後點 icon 會打不開（或顯示無法驗證）。解法很簡單：把 iPhone 接上 Mac（或同一 Wi-Fi），在 Xcode 再按一次 **Run** 重新安裝，效期重新計算。Transcript 不會被保留，所以重要內容請先匯出。

如果之後想長期使用、不想每 7 天重裝，或想用 TestFlight 分享給別人，需要加入 Apple Developer Program（US$99/年）。目前個人使用不需要。

## 疑難排解

**Signing 區出現紅色錯誤 "Signing for LiveSubtitles requires a development team"**
還沒選 Team。照上面步驟 4 選 Personal Team。

**錯誤提到 Bundle Identifier 已被使用 / "Failed to register bundle identifier"**
把 Bundle Identifier 改成一個獨特的字串，例如 `com.chuantungcheng.LiveSubtitles2`（在 Signing & Capabilities 分頁的 Bundle Identifier 欄位修改）。

**Xcode 上方裝置清單看不到我的 iPhone**
確認傳輸線有接好、iPhone 已解鎖並點了「信任這部電腦」。若 Xcode 顯示正在準備裝置（Preparing device），等它跑完。若 iPhone 的 iOS 版本比 Xcode 支援的還新，需要更新 Xcode。

**Run 之後 iPhone 顯示「不受信任的開發者」**
到 iPhone **設定 > 一般 > VPN 與裝置管理**，點你的 Apple ID，選擇 **信任**，再重新打開 App。

**按「開始」後說權限被拒絕**
到 iPhone **設定 > Live Subtitles**，把 **麥克風** 和 **語音辨識** 都打開；或在 App 內點「開啟『設定』允許權限」按鈕。也可以到 **設定 > 隱私權與安全性 > 麥克風 / 語音辨識** 確認。

**有音量表在動，但沒有字幕**
檢查語言選對了沒（英文影片要選 English）；音量再開大、手機再靠近喇叭一點；確認影片不是用耳機在播。某些語言第一次使用時 iOS 可能需要下載辨識資源，保持網路連線等一下再試。

**字幕斷斷續續**
多半是聲音太小或環境太吵。狀態列的「重啟次數」在停頓多時本來就會增加，屬正常；但如果每幾秒就重啟且幾乎不出字，通常是麥克風收到的聲音太弱。看影片時靠近喇叭、提高音量；跟人對話時改用**對話模式**並調高靈敏度，手機拿近一點、麥克風朝向對方。

**跟店員說話完全沒字幕**
多半還在影片模式（自動增益關閉，遠處人聲太小）。切到對話模式、靈敏度先用 3x，手機拿在手上朝向對方。若常需要對話字幕，無線領夾麥克風是最有效的升級。

**切到其他 App 後字幕停了**
iOS 會限制背景麥克風使用。請讓 Live Subtitles 保持在前景，影片用另一台裝置播，或用 Picture in Picture。

## 專案結構

```text
live-subtitles-ios/
├── LiveSubtitles.xcodeproj      # Xcode 專案（雙擊開啟）
├── LiveSubtitles/
│   ├── LiveSubtitlesApp.swift   # App 進入點（@main）
│   ├── ContentView.swift        # 畫面：字幕舞台、控制項、transcript
│   ├── SpeechRecognizer.swift   # 辨識核心：SFSpeechRecognizer + AVAudioEngine、自動重啟
│   ├── CaptionCue.swift         # 資料模型、字幕切行、SRT 匯出
│   └── Assets.xcassets          # App icon 與 accent color
└── README.md
```

技術重點（和網頁版修過的 bug 對應）：辨識 session 結束時先把 interim 文字存入 transcript，再以新的 request/task 快速重啟，audio engine 不中斷。影片模式的 audio session 使用 `.measurement` mode 加 `.mixWithOthers`，減少系統的回音消除／降噪／自動增益把喇叭聲音壓掉，同時讓影片能繼續播放；對話模式改用 `.voiceChat` mode（系統人聲處理）加軟體增益（buffer 複製後放大、tanh soft clipping 防破音），放大遠處人聲。外接麥克風透過 `AVAudioSession.availableInputs` 列出、`setPreferredInput` 選擇，裝置插拔時自動重啟辨識。
