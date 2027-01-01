# Live Subtitles (web version)

A single self-contained `live-subtitles.html` that captions audio playing in
your browser. Open it in desktop Chrome or Edge, share the video tab's audio
(or use the microphone / a local file), and captions appear as rolling
one-to-two-line subtitles, with a pop-out window, a timestamped transcript,
copy-to-clipboard, and `.srt` download.

## Modes （字幕 / 翻譯 / 學習 / 圖片）

A mode switcher at the top splits the app into four modes, sharing one
session: **switching modes never stops listening or loses the transcript**
(the recogniser only restarts, on the same stream, if the recognition
language itself changes).

- **字幕 Captions** — capture plus note-taking: tab / microphone / file
  sources, rolling captions, pop-out, transcript, copy and `.srt`, with
  optional **single-direction real-time translation** (toggle + target
  picker, default 繁體中文（台灣）; no direction buttons — this is for
  quickly recording key points, not conversation) and session-notes
  panels under the transcript （重點 / 任務 / 學習 sub-tabs, see below).
- **翻譯 Translate** — two-way conversation translation, always on in
  this mode. Direction buttons （對方說話 / 我說話） plus a swap button
  switch who is speaking; the default pair is **Italiano ⇄ 繁體中文**
  (both languages are changeable). Microphone is primary (first visit
  defaults to mic + 對話 mode); tab audio remains available. Captions
  show large, original over translation, and the transcript / `.srt`
  stay bilingual.
- **學習 Learn** — collocation candidates extracted from this session's
  transcript with lightweight rules (frequent content-word
  bigrams/trigrams, stopword filtering; English best, small stopword
  sets for Italian/Spanish/French/German, no candidates for
  space-less scripts). Cards show the collocation, its count, the
  source sentence and its translation if one exists. This is **basic
  rule-based extraction, not LLM analysis** — an LLM pass is planned.
- **圖片 Image OCR** — placeholder only: the planned flow
  （上傳圖片 → 辨識文字 → 翻譯） with disabled controls. Browser OCR needs
  a library (e.g. Tesseract.js) or an API, neither bundled yet.

## Spoken languages

English (UK/US/Australia), 中文（台灣）, 中文（简体）, 한국어, 日本語,
Español, Français, Deutsch, and **Italiano (`it-IT`)**.

## Session notes in 字幕 mode （本次談話重點 / 後續任務 / 學習素材）

Under the transcript, three sub-tabs turn the shared session transcript
into notes while you listen. All of this is **basic rule-based
extraction （基本擷取）, not LLM summarisation**:

- **本次談話重點 (key points)** — cues scored by content-word frequency
  across the session, length, position, and marker phrases
  (important / key point / remember / conclusion, 重點 / 結論 / 記得，
  importante / ricordate / in conclusione, …), near-duplicates removed.
  Bullets show timestamp, original and translation; they update live as
  cues arrive and again when you stop, and can be copied as text.
- **後續任務 (follow-up tasks)** — only cues with an explicit action
  marker are listed (need to / should / must / remember to / don't
  forget / deadline / by Friday; 要 / 需要 / 記得 / 別忘了 / 截止；
  devo / dobbiamo / ricordati / non dimenticare / entro, …), with
  timestamp, source and translation, a tick-done checkbox, copy, and an
  empty state when nothing has been detected. Ticked state survives
  mode switches; Clear resets it.
- **學習素材 (learning material)** — a preview of the top collocations
  from this session, with a button into **學習 mode** for the full cards
  (same session; listening and transcript carry over).

## Real-time translation

Translation is available in two places, for two purposes. In **字幕
mode** it is a single-direction toggle (spoken language → chosen
target, default **繁體中文（台灣） (`zh-TW`)**) for recording key points
while you listen; the toggle and target are remembered separately from
翻譯 mode. In **翻譯 mode** it is always on and two-way: the default
pair is **Italiano ⇄ 繁體中文（台灣） (`zh-TW`)**, and either side can be
changed (English, 简体中文， 한국어, 日本語, Español, Français, Deutsch,
Italiano) — so, for example, an Italian speaker can be captioned in
Italian with a Traditional Chinese translation underneath, then a
direction flip recognises Traditional Chinese and translates it into
Italian.

- The original caption (up to two lines) is shown first, with the
  translation in smaller text beneath it, both on the stage and in the
  pop-out window.
- Finished caption lines are translated promptly, in order. The
  in-progress (interim) phrase is translated at most about every two
  seconds, and the previous translation stays on screen until the new one
  arrives, so it doesn't flicker.
- The transcript shows the original line with its translation underneath;
  copied text does the same. In the `.srt` file each cue contains the
  original line(s) followed by the translation as one extra line
  (bilingual subtitles). Translations still pending when you download are
  not included, and the page says so.
- If the spoken and target languages are the same (e.g. English → English),
  translation pauses with an explanatory note instead of making pointless
  requests. 中文（台灣） → 简体中文 still runs, as a script conversion.
- Turning 字幕 translation on (or entering 字幕 mode with it on, or
  entering 翻譯 mode) also translates recent transcript lines that have
  no translation yet (up to 50); flipping direction or switching modes
  does not overwrite translations already made.
- Mode, direction, language pair, the 字幕 spoken language and the 字幕
  translation toggle/target are remembered on the device
  (`localStorage`). The downloaded standalone copy starts back in 字幕
  mode with translation off, default languages, and empty
  transcript/session-notes panels.

### How translation works, and privacy

No API key is needed. Engines are tried in this order:

1. **Chrome's built-in Translator API** (desktop Chrome 138+) when it
   supports the language pair — translation happens **on the device** and
   caption text does not leave it. The language pack may need a one-time
   download, which Chrome only allows after a click, so it is prepared when
   you toggle translation or press Start.
2. **A free keyless online endpoint** (Google Translate's public
   `translate_a/single` endpoint) while the on-device pack downloads or
   where the API is unavailable, with **MyMemory's free API** as a last
   resort. On this path **caption text (not audio) is sent to the
   translation service**, which the page states in its hint/status line.

The online endpoints are free/unofficial tiers and can rate-limit heavy use
(MyMemory's anonymous quota is especially small). Rate limits and network
failures only pause translation, with a status message and automatic retry —
captions themselves keep going.

## How to use

1. Open `live-subtitles.html` in desktop Chrome or Edge.
2. Keep the video open in another tab.
3. Choose tab audio and press **Start captions**.
4. Select the video tab and tick **Also share tab audio**.
5. Press **Share**, then play the video.
6. Use **Pop out captions** to place the captions beside the video.
7. Optionally turn on **Translate captions** in 字幕 mode and pick a
   target language; the 重點 / 任務 / 學習 panels under the transcript
   collect session notes as you listen.

## iOS app

A native SwiftUI iOS version lives in [`ios/`](ios/README.md), with the same
captioning, Italian support, and real-time translation (using Apple's
on-device Translation framework). The four-mode split and the 字幕
session-notes panels described above are web-version features.

## Limitations and privacy

- Tab-audio capture and speech recognition support vary by browser; desktop Chrome is the primary target.
- Some DRM-protected services may block tab-audio capture, in which case microphone mode may work with lower accuracy.
- Chrome speech recognition may send audio to a speech service and may not run entirely on-device.
- Recognition accuracy depends on audio quality, accent, background noise, and the selected language.
- Key points, tasks and collocations are basic rule-based extraction, not LLM analysis; they can miss points and occasionally flag non-tasks, so check them before relying on them.

## Status

Personal prototype, validated with an embedded web video in Chrome.

## License

MIT
