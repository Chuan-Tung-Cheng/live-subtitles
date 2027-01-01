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

- **字幕 Captions** — pure capture: tab / microphone / file sources,
  rolling captions, pop-out, transcript, copy and `.srt`. No translation
  controls.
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

## Real-time translation

Translation lives in **翻譯 mode**, where it is always on; 字幕 mode is
pure capture with translation off. The default pair is **Italiano ⇄
繁體中文（台灣） (`zh-TW`)**, and either side can be changed (English,
简体中文， 한국어, 日本語, Español, Français, Deutsch, Italiano) — so, for
example, an Italian speaker can be captioned in Italian with a
Traditional Chinese translation underneath, then a direction flip
recognises Traditional Chinese and translates it into Italian.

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
- Entering 翻譯 mode also translates recent transcript lines that have
  no translation yet (up to 50); flipping direction does not overwrite
  translations made in the other direction.
- Mode, direction, language pair and the 字幕 spoken language are
  remembered on the device (`localStorage`); old preferences with
  translation on migrate to 翻譯 mode. The downloaded standalone copy
  starts back in 字幕 mode with default languages.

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
