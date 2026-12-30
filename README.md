# Live Subtitles

A single-file web app that generates live subtitles for videos without closed captions.

It can capture audio from a Chrome tab, a microphone, or a local media file, then display rolling one- or two-line captions with a separate full transcript.

## Features

- Live captions from shared Chrome tab audio
- Microphone and local audio/video file modes
- Rolling subtitle display instead of an accumulating article
- Pop-out caption window
- Adjustable caption size and recognition language
- Timestamped transcript with copy and SRT download

## How to use

1. Open `live-subtitles.html` in desktop Chrome or Edge.
2. Keep the video open in another tab.
3. Choose tab audio and press **Start captions**.
4. Select the video tab and tick **Also share tab audio**.
5. Press **Share**, then play the video.
6. Use **Pop out captions** to place the captions beside the video.

## How it works

The app uses the browser's `getDisplayMedia()` API to capture the shared tab's audio track and the Web Speech API's `SpeechRecognition` interface to transcribe it in real time. Interim and final recognition results are chunked into short subtitle lines, while final results are also collected into the transcript.

## Limitations and privacy

- Tab-audio capture and speech recognition support vary by browser; desktop Chrome is the primary target.
- Some DRM-protected services may block tab-audio capture, in which case microphone mode may work with lower accuracy.
- Chrome speech recognition may send audio to a speech service and may not run entirely on-device.
- Recognition accuracy depends on audio quality, accent, background noise, and the selected language.

## Status

Personal prototype, validated with an embedded web video in Chrome.

## License

MIT
