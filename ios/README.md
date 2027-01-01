# Live Subtitles (native iOS app)

An iPhone app with four modes (tabs): **字幕 Captions** turns speech (a video played out loud, a talk, a conversation you are listening to) into live captions with optional real-time translation and rule-based session notes for quickly recording key points, **翻譯 Translate** is a two-way conversation translator, **學習 Learn** extracts collocations from the session transcript, and **圖片 Image** recognises and translates text in a photo. It listens through the microphone, shows large rolling captions on screen, and keeps a full timestamped transcript that you can copy or export as an `.srt` subtitle file. See "Modes" below.

This is the native SwiftUI version of the web-based Live Subtitles, built with iOS's Speech framework (`SFSpeechRecognizer`) and `AVAudioEngine`.

## Features

- Four modes in a tab bar — 字幕 / 翻譯 / 學習 / 圖片 — sharing one session: switching tabs never loses the transcript and never stops listening (see "Modes")
- Live captions: large rolling captions on a black stage; interim text that is not final yet appears in yellow italics and turns white once finalised
- Two listening modes: **Video** (listening to speaker playback) and **Conversation** (listening to the person in front of you, with a sensitivity control); you can switch while listening
- Microphone selection: built-in microphone, wired headset, wireless lavalier receiver, Bluetooth devices and other external microphones
- Language selection: English, Traditional Chinese, Korean, Japanese, Simplified Chinese, Spanish, French, German, Italian (switchable while listening)
- Real-time translation (iOS 18 or later) in the 字幕 tab (toggle + target picker, single-direction listening, on by default) and in the 翻譯 tab, always on there, with two-way conversation controls: **Other person speaking** (對方說話, Italiano → 繁體中文 by default) and **I am speaking** (我說話, 繁體中文 → Italiano, shown extra large to show the other person), plus a swap button; see "Real-time translation" below
- Session notes in the 字幕 tab, under the transcript （重點 / 任務 / 學習 sub-tabs): 本次談話重點 key points and 後續任務 follow-up tasks extracted from the transcript by simple on-device rules （基本擷取； no LLM), each with timestamp and translation, copyable, tasks tickable as done; plus a 學習素材 preview of the top collocations with a jump to the 學習 tab. See "Session notes" below
- Learn tab: collocation cards extracted from the current transcript by simple on-device rules （基本擷取； LLM analysis is planned for later and is not faked)
- Image tab: pick a photo from the library (menu, sign, notice), recognise its text on-device with Vision, edit it if needed, and translate it; no camera yet
- Caption-size slider and a microphone audio-level meter
- Status line: listening state, automatic restart count, and when sound was last heard
- Transcript: every sentence timestamped, with its translation under it when it has one; copy the full text, export bilingual SRT, or clear it
- Screen stays awake while listening
- When a recognition session ends (a pause or the end of a sentence), it restarts automatically within about 100 ms; an unfinished half-sentence is saved into the transcript first so nothing is lost; repeated rapid failures trigger automatic backoff
- Automatic recovery from interruptions such as phone calls and audio-device changes like plugging or unplugging headphones

## Modes

The app is split into four tabs. All four share one session owned by the root view: the recognizer, transcript, languages and translation state survive tab switching, and **switching tabs never stops listening and never clears the transcript**. If you peek at 學習 or 圖片 mid-conversation, recognition keeps running and the transcript keeps growing; those tabs show a green 聆聽中 (listening) banner with a 停止 (stop) button so this is explicit. If you switch into or out of 翻譯 mid-sentence — or toggle 字幕 translation mid-sentence — the half-sentence is saved into the transcript first, under the mode it was spoken in, so its speaker label and language pair stay correct.

- **字幕 Captions** — single-direction listening for quickly recording key points: rolling captions (bilingual when translation is on), transcript with copy/SRT export, recognition-language picker, Video/Conversation listening modes, sensitivity, microphone picker, caption size. Real-time translation has a toggle here (on by default) with a target-language picker （繁體中文 by default, shared with the 翻譯 tab) but no direction buttons — that two-way control is what the 翻譯 tab is for. Sentences captured while the toggle is off are plain captions and are not queued for translation later; turn the toggle on before the part you want translated. Under the transcript, the 重點 / 任務 / 學習 sub-tabs show the session notes (see "Session notes" below).
- **翻譯 Translate** — two-way conversation: 對方說話 / 我說話 direction buttons with a swap button (Italiano ⇄ 繁體中文 by default), source/target language pickers, large dual captions (original plus translation, roughly the top half of the screen), bilingual transcript/SRT. Translation is always on in this tab — there is no toggle. Translation runs while this tab is selected, or while the 字幕 tab is selected with its toggle on; sentences still untranslated when you switch away are translated when translation is active again.
- **學習 Learn** — collocation cards from the current session transcript, extracted on-device by simple rules: frequent content-word bigrams/trigrams with a small multilingual stopword list, ranked by occurrence count, each card showing the phrase, how often it occurred, the source sentence, and its translation when it has one. This is labelled 基本擷取 (basic extraction) in the app: single-occurrence phrases are shown with their count, some candidates will be unnatural pairs, and languages written without spaces (Chinese, Japanese) produce no candidates. LLM-based analysis is planned to replace this later.
- **圖片 Image** — pick a photo from the photo library; Vision (`VNRecognizeTextRequest`) recognises the text on-device using the selected source language as a hint (falling back to automatic language detection), the result is editable and copyable, and the 翻譯 button translates it with the same Apple Translation host as the 翻譯 tab (default Italiano → 繁體中文, swappable). Photo library only for now — no camera capture, so no camera permission. The photo picker itself needs no photo-library permission either.

The recognition language and the translation target are shared between 字幕 and 翻譯 (one microphone, one language pair at a time): changing either in one tab changes it in the other, and the direction buttons always show the current pair. The 圖片 tab has its own source/target pickers, independent of the speech tabs.

## Session notes in the Captions tab （本次談話重點 / 後續任務 / 學習素材）

Under the transcript in the 字幕 tab, three sub-tabs — 重點 / 任務 / 學習 — turn the current session transcript into quick notes. They work while listening (updating each time a sentence finalises or a translation lands) and after stopping, and they read the same shared transcript as every other tab. Extraction is rule-based and on-device, labelled 基本擷取 (basic extraction) in the app; there is no LLM summarisation, and nothing is invented — every item is a verbatim sentence from the transcript with its timestamp and, when it has one, its translation.

- **重點 Key points （本次談話重點）** — the most substantial sentences of the session so far, in chronological order. Sentences are scored by how often their content words recur across the session, by marker phrases ("important", "key point", "remember", 重點， 結論， 記得， "importante", "ricordate", ...), by position (opening sentences, and closing ones once you stop), by length, and by containing a number; near-duplicates are dropped. At most 3 points are shown for a short session, up to 8 for a long one. The 複製 button copies them as a bulleted list with timestamps and translations.
- **任務 Follow-up tasks （後續任務）** — sentences containing an explicit action marker: English "need to / should / must / remember to / don't forget / deadline / by Friday ...", Chinese 需要 / 必須 / 記得 / 別忘了 / 截止 / 明天之前 ... (a bare 要 is not enough — 我要咖啡 is not a task), Italian "devo / dobbiamo / ricordati / non dimenticare / entro domani ...". Requiring a marker keeps false positives down, and each task shows the marker that triggered it （偵測用語） so you can judge it. Tap the square to tick a task done (session only; cleared with the transcript); 複製 copies a `- [ ]` checklist. If nothing has been detected yet, the panel says so.
- **學習 Learning material （學習素材）** — a preview of the top 5 collocations from this session's transcript, and a button that jumps to the 學習 tab for the full list. Same transcript, and listening continues across the jump.

Limits, honestly: only finalised sentences are analysed (not the yellow interim text); a point spread across several short sentences may be missed; tasks phrased without an action marker are missed, and a marker can occasionally flag a non-task ("you should see this"). Treat the panels as a fast first draft of your notes and check the verbatim sentence — that is why it is always shown.

## Real-time translation

In the **字幕 Captions** tab, translation is controlled by the 即時翻譯 toggle (on by default) and the 目標 target picker next to it （繁體中文 by default): single-direction listening, bilingual captions, transcript and SRT, no direction buttons. In the **翻譯 Translate** tab translation is always on, and you pick the source and target languages with the 來源 / 目標 menus (Italiano → 繁體中文 by default; English and every other recognition language are also offered). In both tabs the recognition language is the source. The caption stage takes roughly the top half of the screen in the 翻譯 tab (somewhat less in 字幕， where captions stay primary), with the original and the translation both large (the translation in cyan, and largest of all when you are the speaker, so you can show it to the other person); long sentences wrap and scroll inside the stage instead of being cut off. The translation also appears under each sentence in the transcript, in the copied plain-text transcript (an indented `↳` line), and in exported SRT files as extra line(s) after the original in the same cue (a bilingual cue, at most two lines per language).

How it works and what to expect:

- Translation uses Apple's on-device Translation framework (the same models as Apple's Translate app). It requires **iOS 18 or later**; on iOS 17 the 字幕 and 翻譯 tabs show captions without translation and everything else works as before. The app's deployment target stays iOS 17.
- The first time you use a language pair, the system asks permission to **download the language packs** for that pair. Tip: because 字幕 translation is on by default, the download prompt for the default pair may appear the first time you open the app; accept it once, and also open the 翻譯 tab and swap direction once before you need it, so no prompt interrupts a conversation. Accept the download (stay on Wi-Fi; each pack is a few hundred MB at most) and translation then works fully on-device, including offline. Packs are shared with Apple's Translate app, so a pair you already downloaded there needs no new download. You can review or delete packs in **Settings > Apps > Translate > Downloaded Languages**.
- If you decline the download, or the pair is not supported, captions keep working and a note appears in the tab; the app will not keep prompting for every sentence. To retry after downloading, switch to another tab and back to 翻譯， or toggle 即時翻譯 off and on in 字幕 (in the 圖片 tab, tap 翻譯 again).
- Finalised sentences are translated as soon as they land in the transcript. Interim (yellow, not yet final) text is translated after only a short pause (about 0.35 seconds), and during a long sentence the stable part up to clause punctuation (or a chunk of a long interim) is sent almost immediately, so the translation keeps up instead of waiting for the sentence to end. The previous translation stays on screen until the new one arrives, so the stage does not blank mid-sentence.
- **Two-way conversation:** tap 對方說話 / 我說話 (or the swap button between them) to trade the recognition language and translation target; recognition restarts in the new language, Conversation listening mode is selected, and the transcript keeps both directions with 對方說話 / 我說話 markers (also in copied text). Each sentence remembers its own language pair, so swapping never translates an old sentence with the wrong source language, and existing translations are kept. The first swap into a new direction may prompt for that direction's language-pack download, so swap once before you need it. The pair is whatever languages are currently selected (Italiano ⇄ 繁體中文 by default).
- If the recognition language and the target language are the same, nothing is translated and the app says so; pick a different target.
- Not every pair is supported by Apple's models, and quality varies by pair; short or garbled recognition results also produce poor translations. Translation does not work in the iOS Simulator — test on a real iPhone.

## Listening modes: Video vs Conversation

The 影片 Video / 對話 Conversation picker in the 字幕 and 翻譯 tabs exists because the two situations need opposite audio processing. (The app starts in Conversation mode, matching the travel use; pick Video for speaker playback.)

- **Video mode**: for listening to video audio played through speakers. The system's echo cancellation, noise suppression and automatic gain control are all turned off, so the speaker audio is not suppressed as noise, and the video can keep playing. How to use: put the iPhone near the speaker and turn the volume up.
- **Conversation mode**: for listening to a person in front of you (for example, talking with shop staff). It enables the system's voice processing (echo cancellation, noise suppression, automatic gain control) plus software gain to amplify a voice that is a bit further away. The **Sensitivity** slider (1x–6x, default 3x) controls the amplification: turn it up if the other person is quiet, down if the environment is too noisy or the sound distorts. How to use: hold the phone in your hand with the microphone hole (at the bottom of the phone) facing the other person; within about one metre works best. Do not leave it in a pocket or on a table. Note that Conversation mode may duck (lower) other apps' audio; that is normal.

Switching modes while listening automatically restarts recognition with the new settings, and the transcript is kept.

## External microphones

The Microphone menu lets you choose the input device; the default is "System default". When you connect an external microphone it appears in the list, and selecting it switches over automatically even while listening; unplugging it mid-session returns to the system default and recognition continues. Common options:

- **Wireless lavalier microphone** (receiver plugged into USB-C or Lightning): works best in Conversation mode. Clip the microphone on yourself facing the other person, or, with their consent, place it near them; pickup distance improves a lot immediately.
- **Wired earphones** (such as EarPods): the microphone is on the inline remote; hold it in your hand facing the other person.
- **Bluetooth earbuds / AirPods**: selectable, but AirPods microphones are designed to pick up the wearer's own voice, so they have limited effect on the person in front of you; for talking with shop staff, a lavalier microphone facing the other person works much better.

## Limitations (important)

- **Microphone only**: iOS does not allow any app to capture another app's audio directly (YouTube, Netflix, etc.), so the video audio must be played out loud where the microphone can hear it. If you watch with headphones, the microphone hears nothing and there will be no captions.
- **Best with the video on another device**: for example, play the video on a laptop or TV and put the iPhone near the speaker to read captions. If the video and the captions are on the same iPhone, switching apps may cause the system to stop recognition in the background; using Picture in Picture to float the video above the captions app is a workable setup.
- **Privacy**: by default, speech recognition may send audio to Apple's servers for processing. If the language supports on-device recognition, you can turn on the "Prefer on-device recognition" toggle so audio never leaves the phone (accuracy and language support may be worse). The transcript exists only on the app screen; it is never uploaded or saved automatically, and it disappears when you close the app, so remember to copy or export it first.
- **Translation** needs iOS 18 or later and downloaded language packs (see "Real-time translation" above); it is on-device, so translated text does not leave the phone, but note the separate privacy point above about speech recognition itself.
- **Image OCR** runs on-device with Vision; the photo you pick is not uploaded. Recognition quality depends on the photo: small, blurry, handwritten or heavily stylised text may come out wrong, which is why the recognised text is editable before translating.
- Recognition quality depends on volume, distance and background noise. Putting the iPhone near the speaker and turning the volume up gives the best results.

## Installing on your iPhone (step by step)

You need: a Mac with Xcode installed, an iPhone running iOS 17 or later, and a cable (a cable is recommended the first time; Wi-Fi works afterwards).

1. Unzip `live-subtitles-ios.zip` and open `LiveSubtitles.xcodeproj` in the folder (double-click it and Xcode opens the project).
2. In Xcode's file list on the left, click the blue **LiveSubtitles** project icon at the top.
3. In the middle, make sure **TARGETS > LiveSubtitles** is selected, then open the **Signing & Capabilities** tab.
4. In the **Team** dropdown, choose your **Personal Team** (shown as your name followed by `(Personal Team)`).
   - If the dropdown is empty: go to the Xcode menu **Xcode > Settings > Accounts**, click `+` at the bottom left and sign in with your Apple ID; your Personal Team will then appear.
   - Keep `Automatically manage signing` ticked. The Bundle Identifier is `com.chuantungcheng.LiveSubtitles` and normally does not need changing (if you hit a conflict error, see Troubleshooting below).
5. Connect the iPhone to the Mac with a cable. If the iPhone asks "Trust This Computer?", tap **Trust** and enter your passcode.
6. If the iPhone says Developer Mode needs to be enabled: on the iPhone go to **Settings > Privacy & Security > Developer Mode**, turn it on, restart the iPhone as instructed, and confirm after it boots. Then return to Xcode.
7. In the device menu at the top centre of the Xcode window (which may show a simulator by default), select your **iPhone** (its name appears at the top of the list).
8. Click **Run** at the top left (the ▶ triangle button), or press `Cmd + R`. Xcode compiles the app and installs it on the iPhone; the first time may take a few minutes.
9. When the app opens on the iPhone (it starts on the 字幕 tab), tap **開始 Start** and allow both the **Speech Recognition** and **Microphone** permissions (both are required). The 圖片 tab's photo picker needs no extra permission.
10. Play a video out loud and captions should start appearing. Testing first with an English video and the language set to English is the easiest way to confirm it works.

After that, just tap the Live Subtitles icon on the iPhone home screen whenever you want to use it; no Mac connection is needed (but note the 7-day limit below).

## The 7-day limit with a free Apple ID

Apps installed with a free Apple ID (Personal Team) are signed for only **7 days**. After that, tapping the icon will not open the app (or it will say it cannot be verified). The fix is simple: connect the iPhone to the Mac (or use the same Wi-Fi) and click **Run** in Xcode once more to reinstall; the 7 days start over. The transcript is not preserved, so export anything important first.

If you later want to use it long-term without reinstalling every 7 days, or share it with others via TestFlight, you would need to join the Apple Developer Program (US$99/year). For personal use, that is not necessary.

## Troubleshooting

**Red error in the Signing section: "Signing for LiveSubtitles requires a development team"**
No Team is selected yet. Choose your Personal Team as in step 4 above.

**Error saying the Bundle Identifier is already in use / "Failed to register bundle identifier"**
Change the Bundle Identifier to a unique string, for example `com.chuantungcheng.LiveSubtitles2` (edit it in the Bundle Identifier field on the Signing & Capabilities tab).

**My iPhone does not appear in Xcode's device list**
Check that the cable is connected properly, the iPhone is unlocked, and you tapped "Trust This Computer". If Xcode says it is preparing the device, let it finish. If the iPhone's iOS version is newer than your Xcode supports, update Xcode.

**After Run, the iPhone says "Untrusted Developer"**
On the iPhone go to **Settings > General > VPN & Device Management**, tap your Apple ID, choose **Trust**, then open the app again.

**Tapping Start says permission was denied**
On the iPhone go to **Settings > Live Subtitles** and turn on both **Microphone** and **Speech Recognition**; or tap the "Open Settings to allow permissions" button in the app. You can also check under **Settings > Privacy & Security > Microphone / Speech Recognition**.

**The level meter moves but there are no captions**
Check the language is right (an English video needs English selected); turn the volume up and move the phone closer to the speaker; make sure the video is not playing through headphones. The first time some languages are used, iOS may need to download recognition resources, so stay connected to the network and try again after a short wait.

**Captions are intermittent**
Usually the sound is too quiet or the environment too noisy. The restart count in the status line naturally increases when there are many pauses, which is normal; but if it restarts every few seconds and almost no words appear, the microphone is probably receiving too weak a signal. For video, move closer to the speaker and raise the volume; for conversation, switch to **Conversation mode**, raise the sensitivity, hold the phone closer, and point the microphone at the other person.

**No captions at all when talking with shop staff**
You are probably still in Video mode (automatic gain off, so a distant voice is too quiet). Switch to Conversation mode, start with sensitivity at 3x, and hold the phone in your hand facing the other person. If you often need conversation captions, a wireless lavalier microphone is the most effective upgrade.

**Captions stop after switching to another app**
iOS restricts background microphone use. Keep Live Subtitles in the foreground, play the video on another device, or use Picture in Picture.

## Project structure

```text
live-subtitles-ios/
├── LiveSubtitles.xcodeproj      # Xcode project (double-click to open)
├── LiveSubtitles/
│   ├── LiveSubtitlesApp.swift   # App entry point (@main)
│   ├── ContentView.swift        # Root: shared session state, four tabs, caption stage, controls, transcript, translation host (iOS 18+)
│   ├── SessionNotes.swift       # Captions session notes: key points, follow-up tasks, learn preview (rule-based)
│   ├── LearnView.swift          # Learn tab: basic collocation extraction + cards
│   ├── ImageOCRView.swift       # Image tab: PhotosPicker + Vision OCR + translation
│   ├── SpeechRecognizer.swift   # Recognition core: SFSpeechRecognizer + AVAudioEngine, auto-restart
│   ├── CaptionCue.swift         # Data model, caption line chunking, SRT export, shared language catalogue
│   └── Assets.xcassets          # App icon and accent colour
└── README.md
```

Technical notes (corresponding to the bugs fixed in the web version): when a recognition session ends, interim text is first saved into the transcript, then recognition restarts quickly with a fresh request/task while the audio engine keeps running. In Video mode the audio session uses `.measurement` mode with `.mixWithOthers`, reducing the system's echo cancellation / noise suppression / automatic gain control so speaker audio is not suppressed, while letting the video keep playing; Conversation mode uses `.voiceChat` mode (system voice processing) plus software gain (the buffer is copied, amplified, and soft-clipped with tanh to prevent distortion) to boost a distant voice. External microphones are listed via `AVAudioSession.availableInputs` and selected with `setPreferredInput`, and recognition restarts automatically when devices are plugged or unplugged. Real-time translation uses Apple's Translation framework: an invisible `@available(iOS 18.0, *)` host view owns the `TranslationSession.Configuration` (source = recognition language, with Chinese mapped to `zh-Hant`/`zh-Hans`) and SwiftUI's `.translationTask` vends the session; ContentView bumps a token when a cue finalises, when interim text settles for ~350 ms, or sooner when a stable clause/chunk of a long interim is ready, the host invalidates the configuration, and the task batch-translates all pending cues plus the interim text via `session.translate(batch:)`, calling `prepareTranslation()` once per language pair so the system offers the language-pack download up front. Failures (declined download, unsupported pair) are reported in the tab and not retried for that pair until the languages change or the host view is recreated (leaving and re-entering the 翻譯 tab, toggling 字幕 translation off and on, or tapping 翻譯 again in the 圖片 tab), so captions are never blocked by translation. Mode split: the root `ContentView` owns the recognizer and all session state above a `TabView`, so tab switching cannot stop listening or lose the transcript; the 翻譯 tab stamps cues with a speaker label and target language, the 字幕 tab stamps a target language (no speaker label) only while its translation toggle is on, and the translation host is mounted whenever translation is active (翻譯 tab, or 字幕 with the toggle on), which is why captures made with the toggle off stay plain and pending cues translate when translation is active again. Session notes (`SessionNotes.swift`) are pure rule-based extraction over the finalised cues — content-word document frequency, marker phrases, position and length scoring for key points (near-duplicates dropped by Jaccard similarity), explicit EN/ZH/IT action markers for tasks — recomputed only when the cues change, never on audio-level updates. Learn extraction is pure rule-based tokenising/counting in `CollocationExtractor` (no NLTagger, no LLM). Image OCR uses `PhotosPicker` (out-of-process, no permission) plus `VNRecognizeTextRequest` at `.accurate` level with the photo's EXIF orientation passed to `VNImageRequestHandler`, retrying with automatic language detection if Vision rejects the hinted language; its translation reuses the same `TranslationHost` with the OCR text as the interim text and no pending cues.
