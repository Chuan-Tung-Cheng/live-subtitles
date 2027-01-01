import AVFoundation
import Foundation
import Speech

/// Thread-safe holder for the current recognition request.
/// The audio tap runs on a real-time audio thread, while recognition
/// sessions are restarted on the main actor, so access is lock-guarded.
private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func set(_ newRequest: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        request = newRequest
        lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let current = request
        lock.unlock()
        current?.append(buffer)
    }
}

/// Thread-safe holder for the software gain applied in the audio tap.
/// The slider updates it on the main actor; the tap reads it on the
/// real-time audio thread.
private final class GainBox: @unchecked Sendable {
    private let lock = NSLock()
    private var gain: Float = 1

    func set(_ newGain: Float) {
        lock.lock()
        gain = newGain
        lock.unlock()
    }

    func current() -> Float {
        lock.lock()
        defer { lock.unlock() }
        return gain
    }
}

/// Continuous microphone speech recognition.
///
/// Design notes (learned from the web version's bugs):
/// - iOS ends a recognition task after a pause or a final result, so every
///   session end flushes any interim text into the transcript and restarts
///   with a fresh request/task after ~100 ms. The audio engine keeps running.
/// - Two listening modes, because the two situations want opposite audio
///   processing:
///   - Video: `.measurement` mode with `.mixWithOthers` minimises echo
///     cancellation / noise suppression / AGC that would otherwise suppress
///     speaker-played video audio, and lets the video keep playing.
///   - Conversation: that same lack of processing makes a person across a
///     counter too quiet to recognise, so this mode uses `.voiceChat`
///     (system echo cancellation / noise suppression / AGC, tuned for
///     voices) plus software gain on the buffers before recognition.
///     `.voiceChat` may duck other audio, which is acceptable when the
///     point is hearing the person in front of you.
@MainActor
final class SpeechRecognizer: NSObject, ObservableObject {
    enum AuthorizationState {
        case unknown
        case authorized
        case denied
    }

    enum ListeningMode {
        case video        // listening to a loudspeaker playing a video
        case conversation // listening to a person nearby
    }

    /// One selectable microphone input (built-in, wired headset,
    /// USB-C/Lightning wireless receiver, Bluetooth, ...).
    struct AudioInputOption: Identifiable, Equatable {
        let id: String // AVAudioSessionPortDescription.uid
        let name: String
    }

    // Published UI state.
    @Published private(set) var isListening = false
    @Published private(set) var interimText = ""
    @Published private(set) var cues: [CaptionCue] = []
    @Published private(set) var audioLevel: Float = 0 // 0...1, for the meter
    @Published private(set) var restartCount = 0
    @Published private(set) var lastHeardDate: Date?
    @Published private(set) var status = "尚未開始"
    @Published private(set) var authorizationState: AuthorizationState = .unknown
    @Published private(set) var supportsOnDevice = false
    @Published var preferOnDevice = false
    @Published private(set) var mode: ListeningMode = .video
    /// Software gain for conversation mode (1x-6x), adjusted by the
    /// sensitivity slider. Ignored in video mode.
    @Published var conversationGain: Double = 3 {
        didSet {
            if mode == .conversation {
                gainBox.set(Float(conversationGain))
            }
        }
    }

    @Published private(set) var inputOptions: [AudioInputOption] = []
    /// UID of the chosen input, or nil for the system default.
    @Published private(set) var selectedInputUID: String?

    private(set) var localeIdentifier = "it-IT"

    /// Direction context stamped onto each new cue (two-way mode).
    private var cueSourceLanguage = "it-IT"
    private var cueTargetLanguage = "zh-TW"
    private var cueSpeakerLabel = "對方說話"

    func configureCaptionContext(source: String, target: String, speakerLabel: String) {
        cueSourceLanguage = source
        cueTargetLanguage = target
        cueSpeakerLabel = speakerLabel
    }

    /// Saves any interim text into the transcript immediately, e.g.
    /// before swapping conversation direction.
    func flushInterimNow() {
        flushInterim()
    }

    private let audioEngine = AVAudioEngine()
    private let requestBox = RequestBox()
    private let gainBox = GainBox()
    private var recognizer: SFSpeechRecognizer?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var tapInstalled = false

    /// Incremented whenever a session ends, so stale callbacks from an old
    /// task can be ignored (a task may report both a final result and an error).
    private var generation = 0
    private var restartWorkItem: DispatchWorkItem?
    private var sessionStartDate: Date?
    private var segmentStartDate: Date?
    private var baseDate: Date? // transcript timestamps are relative to this
    private var consecutiveQuickFailures = 0
    private var wasListeningBeforeInterruption = false
    private var lastLevelUpdate = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        installNotificationObservers()
    }

    // MARK: - Public controls

    func setLanguage(_ identifier: String) {
        guard identifier != localeIdentifier else { return }
        localeIdentifier = identifier
        recognizer = SFSpeechRecognizer(locale: Locale(identifier: identifier))
        supportsOnDevice = recognizer?.supportsOnDeviceRecognition ?? false
        if isListening {
            // Restart recognition in the new language, keeping the transcript.
            flushInterim()
            endSessionAndRestart(from: generation)
        }
    }

    func setMode(_ newMode: ListeningMode) {
        guard newMode != mode else { return }
        mode = newMode
        gainBox.set(newMode == .conversation ? Float(conversationGain) : 1)
        guard isListening else { return }
        // The audio session configuration differs per mode, and changing it
        // can change the input format, so restart the engine and tap, then
        // start a fresh recognition session. Transcript is kept.
        restartEngineTapAndSession(
            statusText: newMode == .conversation ? "聆聽中（對話模式）" : "聆聽中（影片模式）")
    }

    /// Refreshes the list of available microphone inputs. Safe to call any
    /// time; also called automatically on route changes.
    func refreshAvailableInputs() {
        if !isListening {
            // availableInputs is only meaningful once the category allows
            // recording; setting the category without activating does not
            // interrupt other audio.
            try? configureAudioSession(activate: false)
        }
        let inputs = AVAudioSession.sharedInstance().availableInputs ?? []
        inputOptions = inputs.map { AudioInputOption(id: $0.uid, name: $0.portName) }
        if let selected = selectedInputUID, !inputs.contains(where: { $0.uid == selected }) {
            selectedInputUID = nil
        }
    }

    /// Chooses a microphone input (nil = system default) and, if listening,
    /// restarts recognition cleanly on the new device.
    func setPreferredInput(uid: String?) {
        guard uid != selectedInputUID else { return }
        selectedInputUID = uid
        if !isListening {
            try? configureAudioSession(activate: false)
            return
        }
        restartEngineTapAndSession(statusText: "聆聽中（已切換麥克風）")
    }

    /// Full restart after an audio configuration change (mode or input
    /// device): flush interim text, rebuild engine/tap with the new
    /// configuration, then start a fresh recognition session.
    private func restartEngineTapAndSession(statusText: String) {
        flushInterim()
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        do {
            try configureAudioSession()
            try startEngineIfNeeded()
        } catch {
            status = "無法重新啟動麥克風：\(error.localizedDescription)"
            return
        }
        refreshAvailableInputs()
        status = statusText
        endSessionAndRestart(from: generation)
    }

    func start() {
        guard !isListening else { return }
        status = "正在請求權限…"
        Task {
            let speechOK = await requestSpeechAuthorization()
            guard speechOK else {
                authorizationState = .denied
                status = "語音辨識權限被拒絕，請到「設定」開啟後再試"
                return
            }
            let micOK = await requestMicrophoneAuthorization()
            guard micOK else {
                authorizationState = .denied
                status = "麥克風權限被拒絕，請到「設定」開啟後再試"
                return
            }
            authorizationState = .authorized
            beginListening()
        }
    }

    func stop() {
        guard isListening else { return }
        isListening = false
        generation += 1 // invalidate pending callbacks
        restartWorkItem?.cancel()
        restartWorkItem = nil
        flushInterim()
        recognitionTask?.cancel()
        recognitionTask = nil
        requestBox.set(nil)
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        audioLevel = 0
        status = "已停止"
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func clearTranscript() {
        cues = []
        interimText = ""
        segmentStartDate = nil
        if !isListening { baseDate = nil }
    }

    /// Attaches a translation to a finalised cue (real-time translation
    /// results arrive asynchronously, after the cue already exists).
    func setTranslation(_ text: String, for cueID: UUID) {
        guard let index = cues.firstIndex(where: { $0.id == cueID }) else { return }
        cues[index].translation = text
    }

    /// Drops all cue translations, e.g. when the target language
    /// changes and every cue needs re-translating.
    func clearTranslations() {
        for index in cues.indices {
            cues[index].translation = nil
        }
    }

    // MARK: - Authorization

    private func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private func requestMicrophoneAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.shared.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: - Listening lifecycle

    private func beginListening() {
        if recognizer == nil || recognizer?.locale.identifier != localeIdentifier {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
            supportsOnDevice = recognizer?.supportsOnDeviceRecognition ?? false
        }
        guard let recognizer, recognizer.isAvailable else {
            status = "這個語言的語音辨識目前無法使用"
            return
        }

        do {
            try configureAudioSession()
            try startEngineIfNeeded()
        } catch {
            status = "無法啟動麥克風：\(error.localizedDescription)"
            return
        }

        if baseDate == nil { baseDate = Date() }
        isListening = true
        refreshAvailableInputs()
        consecutiveQuickFailures = 0
        status = "聆聽中"
        generation += 1
        beginRecognitionSession()
    }

    /// Applies the audio session configuration for the current mode,
    /// including the chosen input device. With `activate: false` only the
    /// category/preference are set (used to enumerate inputs before start).
    private func configureAudioSession(activate: Bool = true) throws {
        let session = AVAudioSession.sharedInstance()
        switch mode {
        case .video:
            // .measurement minimises system processing (echo cancellation,
            // noise suppression, AGC) that suppresses speaker playback.
            // .mixWithOthers lets the video keep playing; .defaultToSpeaker
            // keeps its sound coming out of the loudspeaker we listen to.
            try session.setCategory(.playAndRecord, mode: .measurement,
                                    options: [.mixWithOthers, .defaultToSpeaker])
        case .conversation:
            // .voiceChat turns on the system's voice processing (echo
            // cancellation, noise suppression, AGC), which lifts a person
            // standing a metre or two away. It may duck other audio and
            // we drop .mixWithOthers so the processing fully applies;
            // software gain in the tap does the rest.
            try session.setCategory(.playAndRecord, mode: .voiceChat,
                                    options: [.defaultToSpeaker])
        }
        // Reapply the chosen microphone (setCategory can reset it).
        // If the device has vanished, fall back to the system default.
        if let uid = selectedInputUID,
           let port = session.availableInputs?.first(where: { $0.uid == uid }) {
            try? session.setPreferredInput(port)
        } else {
            if selectedInputUID != nil { selectedInputUID = nil }
            try? session.setPreferredInput(nil)
        }
        if activate {
            try session.setActive(true)
        }
    }

    private func startEngineIfNeeded() throws {
        if !tapInstalled {
            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            let box = requestBox
            let gains = gainBox
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                // In conversation mode, amplify a copy of the buffer before
                // recognition (never modify the tap's own buffer). The
                // level meter reads the same buffer, so it shows the
                // post-gain level.
                let gain = gains.current()
                let effective = gain > 1.01 ? Self.amplifiedCopy(of: buffer, gain: gain) : buffer
                box.append(effective)
                let level = Self.level(from: effective)
                Task { @MainActor [weak self] in
                    self?.updateLevel(level)
                }
            }
            tapInstalled = true
        }
        if !audioEngine.isRunning {
            audioEngine.prepare()
            try audioEngine.start()
        }
    }

    private func beginRecognitionSession() {
        guard isListening, let recognizer else { return }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if preferOnDevice && recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        requestBox.set(request)
        sessionStartDate = Date()
        segmentStartDate = nil

        let sessionGeneration = generation
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            // Extract plain values before hopping to the main actor.
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let errorDescription = error?.localizedDescription
            Task { @MainActor [weak self] in
                self?.handleResult(text: text, isFinal: isFinal,
                                   errorDescription: errorDescription,
                                   generation: sessionGeneration)
            }
        }
        status = "聆聽中"
    }

    private func handleResult(text: String?, isFinal: Bool,
                              errorDescription: String?, generation sessionGeneration: Int) {
        guard isListening, sessionGeneration == generation else { return }

        if let text, !text.isEmpty {
            lastHeardDate = Date()
            if segmentStartDate == nil { segmentStartDate = Date() }
            if isFinal {
                appendCue(text: text)
                interimText = ""
                endSessionAndRestart(from: sessionGeneration)
                return
            }
            interimText = text
        }

        if errorDescription != nil {
            // Sessions also end with an error after silence. That is normal:
            // keep whatever interim text we have and restart.
            endSessionAndRestart(from: sessionGeneration)
        }
    }

    /// Ends the current session and schedules a fresh one. Interim text is
    /// flushed into the transcript first so nothing is lost.
    private func endSessionAndRestart(from sessionGeneration: Int) {
        guard isListening, sessionGeneration == generation else { return }
        generation += 1 // any further callbacks from the old task are stale
        flushInterim()
        recognitionTask?.cancel()
        recognitionTask = nil
        requestBox.set(nil)

        // Back off only if sessions keep dying almost immediately;
        // a normal pause/final restart happens after ~100 ms.
        let sessionDuration = sessionStartDate.map { Date().timeIntervalSince($0) } ?? 0
        let delay: TimeInterval
        if sessionDuration < 2 {
            consecutiveQuickFailures += 1
            delay = min(0.1 * pow(2.0, Double(consecutiveQuickFailures)), 2.0)
            status = "重新連線中…"
        } else {
            consecutiveQuickFailures = 0
            delay = 0.1
        }

        restartWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isListening else { return }
                self.restartCount += 1
                self.beginRecognitionSession()
            }
        }
        restartWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    // MARK: - Transcript

    private func flushInterim() {
        let text = interimText.trimmingCharacters(in: .whitespacesAndNewlines)
        interimText = ""
        guard !text.isEmpty else { return }
        appendCue(text: text)
    }

    private func appendCue(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let base = baseDate ?? Date()
        let start = (segmentStartDate ?? Date()).timeIntervalSince(base)
        let end = Date().timeIntervalSince(base)
        cues.append(CaptionCue(start: max(0, start), end: max(end, start + 0.5), text: trimmed,
                               sourceLanguage: cueSourceLanguage,
                               targetLanguage: cueTargetLanguage,
                               speakerLabel: cueSpeakerLabel))
        segmentStartDate = nil
    }

    // MARK: - Audio level

    private func updateLevel(_ level: Float) {
        // Throttle UI updates to about 10 per second.
        let now = Date()
        guard now.timeIntervalSince(lastLevelUpdate) > 0.1 else { return }
        lastLevelUpdate = now
        audioLevel = level
    }

    /// Returns a copy of the buffer with samples scaled by `gain` and soft
    /// clipping (tanh) so loud peaks compress instead of distorting harshly.
    private nonisolated static func amplifiedCopy(of buffer: AVAudioPCMBuffer, gain: Float) -> AVAudioPCMBuffer {
        guard let source = buffer.floatChannelData,
              let copy = AVAudioPCMBuffer(pcmFormat: buffer.format,
                                          frameCapacity: buffer.frameLength),
              let destination = copy.floatChannelData else {
            return buffer
        }
        copy.frameLength = buffer.frameLength
        let frames = Int(buffer.frameLength)
        for channel in 0..<Int(buffer.format.channelCount) {
            let input = source[channel]
            let output = destination[channel]
            for i in 0..<frames {
                output[i] = tanhf(input[i] * gain)
            }
        }
        return copy
    }

    /// RMS of the buffer, mapped from dBFS to 0...1 for display.
    private nonisolated static func level(from buffer: AVAudioPCMBuffer) -> Float {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) {
            sum += channel[i] * channel[i]
        }
        let rms = sqrt(sum / Float(buffer.frameLength))
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms) // roughly -60 (silence) to 0 (full scale)
        return min(1, max(0, (db + 60) / 60))
    }

    // MARK: - Interruptions and route changes

    private func installNotificationObservers() {
        let center = NotificationCenter.default

        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let typeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsValue = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleInterruption(typeValue: typeValue, optionsValue: optionsValue)
            }
        })

        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                self?.handleRouteChange(reasonValue: reasonValue)
            }
        })

        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleEngineConfigurationChange()
            }
        })
    }

    private func handleInterruption(typeValue: UInt?, optionsValue: UInt?) {
        guard let typeValue, let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            wasListeningBeforeInterruption = isListening
            if isListening {
                flushInterim()
                status = "已暫停（來電或系統中斷）"
            }
        case .ended:
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue ?? 0)
            if wasListeningBeforeInterruption && options.contains(.shouldResume) && isListening {
                restartEngineAndSession()
            }
            wasListeningBeforeInterruption = false
        @unknown default:
            break
        }
    }

    private func handleRouteChange(reasonValue: UInt?) {
        // Always refresh the picker list (device plugged in or removed).
        let previouslySelected = selectedInputUID
        refreshAvailableInputs()
        guard isListening, let reasonValue,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
        if previouslySelected != nil && selectedInputUID == nil {
            // The chosen microphone was unplugged mid-session: fall back to
            // the system default and restart recognition cleanly.
            restartEngineTapAndSession(statusText: "聆聽中（麥克風已移除，改用系統預設）")
        } else if reason == .oldDeviceUnavailable || reason == .newDeviceAvailable {
            // Headphones plugged/unplugged etc. Make sure the engine is alive.
            if !audioEngine.isRunning {
                restartEngineAndSession()
            } else {
                status = "聆聽中（音訊裝置已變更）"
            }
        }
    }

    private func handleEngineConfigurationChange() {
        guard isListening else { return }
        // The input format may have changed; reinstall the tap and restart.
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        restartEngineAndSession()
    }

    private func restartEngineAndSession() {
        guard isListening else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            try startEngineIfNeeded()
        } catch {
            status = "無法重新啟動麥克風：\(error.localizedDescription)"
            return
        }
        endSessionAndRestart(from: generation)
    }
}
