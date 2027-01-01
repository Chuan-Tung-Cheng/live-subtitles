# Live Subtitles (native iOS app)

An iPhone app that turns video audio played out loud into live captions. It listens to speaker playback through the microphone, shows only the latest one or two rolling caption lines on screen, and keeps a full timestamped transcript below that you can copy or export as an `.srt` subtitle file.

This is the native SwiftUI version of the web-based Live Subtitles, built with iOS's Speech framework (`SFSpeechRecognizer`) and `AVAudioEngine`.

## Features

- Live captions: only the latest 1–2 lines are shown; interim text that is not final yet appears in yellow italics and turns white once finalised
- Two listening modes: **Video** (listening to speaker playback) and **Conversation** (listening to the person in front of you, with a sensitivity control); you can switch while listening
- Microphone selection: built-in microphone, wired headset, wireless lavalier receiver, Bluetooth devices and other external microphones
- Language selection: English, Traditional Chinese, Korean, Japanese, Simplified Chinese, Spanish, French, German, Italian (switchable while listening)
- Real-time translation (iOS 18 or later) with two-way conversation controls: **Other person speaking** (對方說話, Italiano → 繁體中文 by default) and **I am speaking** (我說話, 繁體中文 → Italiano, shown extra large to show the other person), plus a swap button; see "Real-time translation" below
- Caption-size slider and a microphone audio-level meter
- Status line: listening state, automatic restart count, and when sound was last heard
- Transcript: every sentence timestamped; copy the full text, export SRT (at most two lines per cue), or clear it
- Screen stays awake while listening
- When a recognition session ends (a pause or the end of a sentence), it restarts automatically within about 100 ms; an unfinished half-sentence is saved into the transcript first so nothing is lost; repeated rapid failures trigger automatic backoff
- Automatic recovery from interruptions such as phone calls and audio-device changes like plugging or unplugging headphones

## Real-time translation

Turn on the **Real-time translation** toggle (即時翻譯) and pick a target language with the **Translate into** menu (翻譯成; Traditional Chinese by default — English and every other recognition language are also offered). The recognition language is the source, so for an Italian video: set the recognition language to Italiano, turn translation on, and leave the target as 繁體中文. The caption stage takes roughly the top half of the screen while translation is on, with the original and the translation both large (the translation in cyan, and largest of all when you are the speaker, so you can show it to the other person); long sentences wrap and scroll inside the stage instead of being cut off. The translation also appears under each sentence in the transcript, in the copied plain-text transcript (an indented `↳` line), and in exported SRT files as extra line(s) after the original in the same cue (a bilingual cue, at most two lines per language).

How it works and what to expect:

- Translation uses Apple's on-device Translation framework (the same models as Apple's Translate app). It requires **iOS 18 or later**; on iOS 17 the toggle is disabled and everything else works as before. The app's deployment target stays iOS 17.
- The first time you use a language pair, the system asks permission to **download the language packs** for that pair. Tip: turn translation on before pressing Start, so the download prompt does not interrupt listening. Accept the download (stay on Wi-Fi; each pack is a few hundred MB at most) and translation then works fully on-device, including offline. Packs are shared with Apple's Translate app, so a pair you already downloaded there needs no new download. You can review or delete packs in **Settings > Apps > Translate > Downloaded Languages**.
- If you decline the download, or the pair is not supported, captions keep working and a note appears under the toggle; the app will not keep prompting for every sentence. To retry, turn the toggle off and on again.
- Finalised sentences are translated as soon as they land in the transcript. Interim (yellow, not yet final) text is translated after only a short pause (about 0.35 seconds), and during a long sentence the stable part up to clause punctuation (or a chunk of a long interim) is sent almost immediately, so the translation keeps up instead of waiting for the sentence to end. The previous translation stays on screen until the new one arrives, so the stage does not blank mid-sentence.
- **Two-way conversation:** tap 對方說話 / 我說話 (or the swap button between them) to trade the recognition language and translation target; recognition restarts in the new language, translation and Conversation mode turn on, and the transcript keeps both directions with 對方說話 / 我說話 markers (also in copied text). Each sentence remembers its own language pair, so swapping never translates an old sentence with the wrong source language, and existing translations are kept. The first swap into a new direction may prompt for that direction's language-pack download, so swap once before you need it. The pair is whatever languages are currently selected (Italiano ⇄ 繁體中文 by default).
- If the recognition language and the target language are the same, nothing is translated and the app says so; pick a different target.
- Not every pair is supported by Apple's models, and quality varies by pair; short or garbled recognition results also produce poor translations. Translation does not work in the iOS Simulator — test on a real iPhone.

## Listening modes: Video vs Conversation

The Video / Conversation toggle at the top of the screen exists because the two situations need opposite audio processing:

- **Video mode** (default): for listening to video audio played through speakers. The system's echo cancellation, noise suppression and automatic gain control are all turned off, so the speaker audio is not suppressed as noise, and the video can keep playing. How to use: put the iPhone near the speaker and turn the volume up.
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
9. When the app opens on the iPhone, tap **Start** and allow both the **Speech Recognition** and **Microphone** permissions (both are required).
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
│   ├── ContentView.swift        # UI: caption stage, controls, transcript, translation host (iOS 18+)
│   ├── SpeechRecognizer.swift   # Recognition core: SFSpeechRecognizer + AVAudioEngine, auto-restart
│   ├── CaptionCue.swift         # Data model, caption line chunking, SRT export
│   └── Assets.xcassets          # App icon and accent colour
└── README.md
```

Technical notes (corresponding to the bugs fixed in the web version): when a recognition session ends, interim text is first saved into the transcript, then recognition restarts quickly with a fresh request/task while the audio engine keeps running. In Video mode the audio session uses `.measurement` mode with `.mixWithOthers`, reducing the system's echo cancellation / noise suppression / automatic gain control so speaker audio is not suppressed, while letting the video keep playing; Conversation mode uses `.voiceChat` mode (system voice processing) plus software gain (the buffer is copied, amplified, and soft-clipped with tanh to prevent distortion) to boost a distant voice. External microphones are listed via `AVAudioSession.availableInputs` and selected with `setPreferredInput`, and recognition restarts automatically when devices are plugged or unplugged. Real-time translation uses Apple's Translation framework: an invisible `@available(iOS 18.0, *)` host view owns the `TranslationSession.Configuration` (source = recognition language, with Chinese mapped to `zh-Hant`/`zh-Hans`) and SwiftUI's `.translationTask` vends the session; ContentView bumps a token when a cue finalises, when interim text settles for ~350 ms, or sooner when a stable clause/chunk of a long interim is ready, the host invalidates the configuration, and the task batch-translates all pending cues plus the interim text via `session.translate(batch:)`, calling `prepareTranslation()` once per language pair so the system offers the language-pack download up front. Failures (declined download, unsupported pair) are reported under the toggle and not retried for that pair until the languages change or translation is toggled off and on, so captions are never blocked by translation.
