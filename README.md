# Live Subtitles (web version)

A single self-contained `live-subtitles.html` that captions audio playing in
your browser. Open it in desktop Chrome or Edge, share the video tab's audio
(or use the microphone / a local file), and captions appear as rolling
one-to-two-line subtitles, with a pop-out window, a timestamped transcript,
copy-to-clipboard, and `.srt` download.

## Spoken languages

English (UK/US/Australia), 中文（台灣）, 中文（简体）, 한국어, 日本語,
Español, Français, Deutsch, and **Italiano (`it-IT`)**.

## Real-time translation

Translation is **off until you turn it on** (「即時翻譯 · Translate
captions」). The target language defaults to **繁體中文（台灣） (`zh-TW`)**
and can also be English, 简体中文， 한국어, 日本語, Español, Français,
Deutsch, or Italiano — so, for example, an Italian video can be captioned in
Italian with a Traditional Chinese translation underneath.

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
- Turning translation on mid-video also translates the most recent
  transcript lines (up to 50).
- Spoken language and translation choices are remembered on the device
  (`localStorage`); the downloaded standalone copy starts with translation
  off again.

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
7. Optionally turn on **Translate captions** and pick a target language.

## iOS app

A native SwiftUI iOS version lives in [`ios/`](ios/README.md), with the same
captioning, Italian support, and real-time translation (using Apple's
on-device Translation framework).

## Limitations and privacy

- Tab-audio capture and speech recognition support vary by browser; desktop Chrome is the primary target.
- Some DRM-protected services may block tab-audio capture, in which case microphone mode may work with lower accuracy.
- Chrome speech recognition may send audio to a speech service and may not run entirely on-device.
- Recognition accuracy depends on audio quality, accent, background noise, and the selected language.

## Status

Personal prototype, validated with an embedded web video in Chrome.

## License

MIT
