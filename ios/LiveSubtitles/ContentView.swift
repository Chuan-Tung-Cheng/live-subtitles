import SwiftUI
import Translation
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var recognizer = SpeechRecognizer()
    @State private var language = "en-US"
    @State private var mode: SpeechRecognizer.ListeningMode = .video
    @State private var captionSize: Double = 34
    @State private var showSRTExporter = false
    @State private var copied = false

    // Real-time translation (Apple Translation framework, iOS 18+).
    // The recognition language is the source; target defaults to
    // Traditional Chinese.
    @State private var translationEnabled = false
    @State private var targetLanguage = "zh-TW"
    @State private var interimTranslation = ""
    @State private var interimTranslationSource = ""
    @State private var translationStatus: String?
    /// Incremented whenever there is new text to translate; the
    /// TranslationHost watches it and re-runs its translation task.
    @State private var translationToken = 0
    /// Cues recognised in a previous source language; they are not
    /// translated with the new source language after a switch.
    @State private var skippedCueIDs: Set<UUID> = []
    @State private var interimDebounce: Task<Void, Never>?
    @State private var lastInterimRequested = ""

    private let languages: [(id: String, label: String)] = [
        ("en-US", "English"),
        ("zh-TW", "繁體中文"),
        ("ko-KR", "한국어"),
        ("ja-JP", "日本語"),
        ("zh-CN", "简体中文"),
        ("es-ES", "Español"),
        ("fr-FR", "Français"),
        ("de-DE", "Deutsch"),
        ("it-IT", "Italiano"),
    ]

    /// Programmatic translation (TranslationSession) needs iOS 18;
    /// the app itself still runs on iOS 17 without it.
    private var translationAvailable: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    /// Maps a recognition locale to the language code the Translation
    /// framework expects (it distinguishes Chinese by script, and uses
    /// bare language codes for the others).
    private func translationCode(for localeID: String) -> String {
        switch localeID {
        case "zh-TW": return "zh-Hant"
        case "zh-CN": return "zh-Hans"
        default: return String(localeID.prefix(2))
        }
    }

    private var sameLanguage: Bool {
        translationCode(for: language) == translationCode(for: targetLanguage)
    }

    /// Finalised cues still waiting for a translation.
    private var pendingCues: [(id: UUID, text: String)] {
        recognizer.cues
            .filter { $0.translation == nil && !skippedCueIDs.contains($0.id) }
            .map { (id: $0.id, text: $0.text) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                captionStage
                controls
                Divider()
                transcriptSection
            }
            .padding()
            .navigationTitle("Live Subtitles")
            .navigationBarTitleDisplayMode(.inline)
        }
        // Invisible host that owns the TranslationSession; see below.
        .overlay { translationHost }
        .onAppear {
            recognizer.refreshAvailableInputs()
        }
        .onChange(of: language) { _, newValue in
            recognizer.setLanguage(newValue)
            // Existing cues were recognised in the old language, so do
            // not translate them as if they were in the new one.
            skippedCueIDs.formUnion(recognizer.cues.map(\.id))
            interimTranslation = ""
            interimTranslationSource = ""
            lastInterimRequested = ""
            translationStatus = nil
            if translationEnabled { translationToken += 1 }
        }
        .onChange(of: mode) { _, newValue in
            recognizer.setMode(newValue)
        }
        .onChange(of: translationEnabled) { _, enabled in
            translationStatus = nil
            if enabled {
                lastInterimRequested = ""
                translationToken += 1
            } else {
                interimDebounce?.cancel()
            }
        }
        .onChange(of: targetLanguage) { _, _ in
            // Old translations are in the wrong language now; clear
            // them so every cue is re-translated into the new target.
            recognizer.clearTranslations()
            skippedCueIDs = []
            interimTranslation = ""
            interimTranslationSource = ""
            lastInterimRequested = ""
            translationStatus = nil
            if translationEnabled { translationToken += 1 }
        }
        .onChange(of: recognizer.cues.count) { _, _ in
            // A sentence just finalised: translate it (and anything
            // else still pending) straight away.
            if translationEnabled { translationToken += 1 }
        }
        .onChange(of: recognizer.interimText) { _, text in
            scheduleInterimTranslation(for: text)
        }
        .onChange(of: recognizer.isListening) { _, listening in
            // Keep the screen awake while captions are running.
            UIApplication.shared.isIdleTimerDisabled = listening
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .fileExporter(
            isPresented: $showSRTExporter,
            document: SRTDocument(text: TranscriptExporter.srt(cues: recognizer.cues)),
            contentType: .plainText,
            defaultFilename: "live-subtitles.srt"
        ) { _ in }
    }

    /// Throttles interim translation: interim text changes several
    /// times a second, so wait for a short pause in changes (800 ms)
    /// and skip text that was already sent for translation.
    private func scheduleInterimTranslation(for text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            interimTranslation = ""
            interimTranslationSource = ""
            return
        }
        guard translationEnabled, !sameLanguage, trimmed != lastInterimRequested else { return }
        interimDebounce?.cancel()
        interimDebounce = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            lastInterimRequested = recognizer.interimText
                .trimmingCharacters(in: .whitespacesAndNewlines)
            translationToken += 1
        }
    }

    @ViewBuilder
    private var translationHost: some View {
        if translationEnabled, !sameLanguage, #available(iOS 18.0, *) {
            TranslationHost(
                sourceCode: translationCode(for: language),
                targetCode: translationCode(for: targetLanguage),
                token: translationToken,
                pendingCues: pendingCues,
                interimText: recognizer.interimText,
                onCueTranslation: { id, text in
                    recognizer.setTranslation(text, for: id)
                },
                onInterimTranslation: { source, text in
                    interimTranslationSource = source
                    interimTranslation = text
                },
                onStatus: { translationStatus = $0 }
            )
            .allowsHitTesting(false)
        }
    }

    // MARK: - Caption stage (latest 1-2 rolling lines)

    private var captionStage: some View {
        let showingInterim = !recognizer.interimText.isEmpty
        let sourceText = showingInterim ? recognizer.interimText : (recognizer.cues.last?.text ?? "")
        let lines = CaptionText.latestLines(sourceText)

        // Translation shown under the original. For interim text, only
        // show a translation whose source is a prefix of what is on
        // screen now, so a stale translation never sits under new text.
        let translationText: String = {
            guard translationEnabled, !sameLanguage else { return "" }
            if showingInterim {
                guard !interimTranslationSource.isEmpty,
                      recognizer.interimText.hasPrefix(interimTranslationSource)
                else { return "" }
                return interimTranslation
            }
            return recognizer.cues.last?.translation ?? ""
        }()
        let translationLines = CaptionText.latestLines(translationText)

        return ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.black)
            if lines.isEmpty {
                Text(recognizer.isListening ? "等待語音…"
                     : (mode == .conversation ? "按「開始」後開始對話" : "按「開始」後播放影片"))
                    .font(.system(size: 20))
                    .foregroundStyle(.gray)
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: captionSize, weight: .semibold))
                            // Interim (not yet finalised) text is shown in yellow
                            // italic so it is visually distinct from final text.
                            .italic(showingInterim)
                            .foregroundStyle(showingInterim ? Color.yellow : Color.white)
                            .multilineTextAlignment(.center)
                    }
                    if !translationLines.isEmpty {
                        ForEach(Array(translationLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: max(16, captionSize * 0.62), weight: .medium))
                                .foregroundStyle(Color.cyan)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                .padding()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: translationEnabled ? 250 : 190)
        .animation(.easeInOut(duration: 0.15), value: lines)
        .animation(.easeInOut(duration: 0.15), value: translationLines)
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 12) {
            // Listening mode: 影片 = loudspeaker playback (processing off),
            // 對話 = person nearby (voice processing + software gain).
            Picker("模式", selection: $mode) {
                Text("影片").tag(SpeechRecognizer.ListeningMode.video)
                Text("對話").tag(SpeechRecognizer.ListeningMode.conversation)
            }
            .pickerStyle(.segmented)

            HStack(spacing: 12) {
                Button {
                    if recognizer.isListening {
                        recognizer.stop()
                    } else {
                        recognizer.start()
                    }
                } label: {
                    Label(recognizer.isListening ? "停止" : "開始",
                          systemImage: recognizer.isListening ? "stop.fill" : "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(recognizer.isListening ? .red : .accentColor)

                Picker("語言", selection: $language) {
                    ForEach(languages, id: \.id) { option in
                        Text(option.label).tag(option.id)
                    }
                }
                .pickerStyle(.menu)
            }

            // Real-time translation toggle and target language.
            Toggle("即時翻譯", isOn: $translationEnabled)
                .font(.subheadline)
                .disabled(!translationAvailable)

            if !translationAvailable {
                Text("即時翻譯需要 iOS 18 或以上版本。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if translationEnabled {
                HStack(spacing: 8) {
                    Text("翻譯成")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("翻譯成", selection: $targetLanguage) {
                        ForEach(languages, id: \.id) { option in
                            Text(option.label).tag(option.id)
                        }
                    }
                    .pickerStyle(.menu)
                }
                if sameLanguage {
                    Text("辨識語言與翻譯目標相同，不會翻譯；請選擇不同語言。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if let translationStatus {
                    Text(translationStatus)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("翻譯在裝置上進行；第一次使用某個語言組合時，系統會詢問是否下載語言包。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            // Audio level meter.
            HStack(spacing: 8) {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.secondary)
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.25))
                        Capsule()
                            .fill(levelColor)
                            .frame(width: geometry.size.width * CGFloat(recognizer.audioLevel))
                    }
                }
                .frame(height: 10)
            }

            if mode == .conversation {
                HStack(spacing: 8) {
                    Text("靈敏度")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Slider(value: $recognizer.conversationGain, in: 1...6, step: 0.5)
                    Text(String(format: "%.1fx", recognizer.conversationGain))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 40)
                }
                Text("手機拿在手上、麥克風孔朝向對方，距離一公尺內效果最好；太吵或破音就把靈敏度調低。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Microphone input picker (built-in, wired headset, wireless
            // lavalier receiver, Bluetooth, ...). 系統預設 = system choice.
            HStack(spacing: 8) {
                Text("麥克風")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("麥克風", selection: Binding(
                    get: { recognizer.selectedInputUID ?? "" },
                    set: { recognizer.setPreferredInput(uid: $0.isEmpty ? nil : $0) }
                )) {
                    Text("系統預設").tag("")
                    ForEach(recognizer.inputOptions) { option in
                        Text(option.name).tag(option.id)
                    }
                }
                .pickerStyle(.menu)
            }

            HStack(spacing: 8) {
                Text("字幕大小")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Slider(value: $captionSize, in: 22...52, step: 1)
                Text("\(Int(captionSize))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 28)
            }

            Toggle("優先使用裝置端辨識（若支援）", isOn: $recognizer.preferOnDevice)
                .font(.subheadline)
                .disabled(!recognizer.supportsOnDevice)

            // Status / diagnostics line.
            HStack(spacing: 6) {
                Circle()
                    .fill(recognizer.isListening ? Color.green : Color.secondary)
                    .frame(width: 8, height: 8)
                Text(recognizer.status)
                Text("· 重啟 \(recognizer.restartCount) 次")
                if let lastHeard = recognizer.lastHeardDate {
                    Text("· 上次聽到 \(lastHeard.formatted(date: .omitted, time: .standard))")
                }
                Spacer()
            }
            .font(.footnote)
            .foregroundStyle(.secondary)

            if recognizer.authorizationState == .denied {
                Button("開啟「設定」允許權限") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.subheadline)
            }
        }
    }

    private var levelColor: Color {
        switch recognizer.audioLevel {
        case ..<0.6: return .green
        case ..<0.85: return .yellow
        default: return .red
        }
    }

    // MARK: - Transcript

    private var transcriptSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Transcript")
                    .font(.headline)
                Spacer()
                Button(copied ? "已複製" : "複製") {
                    UIPasteboard.general.string = TranscriptExporter.plainText(cues: recognizer.cues)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                }
                .disabled(recognizer.cues.isEmpty)
                Button("匯出 SRT") { showSRTExporter = true }
                    .disabled(recognizer.cues.isEmpty)
                Button("清除", role: .destructive) {
                    recognizer.clearTranscript()
                    skippedCueIDs = []
                    interimTranslation = ""
                    interimTranslationSource = ""
                    lastInterimRequested = ""
                }
                .disabled(recognizer.cues.isEmpty && recognizer.interimText.isEmpty)
            }
            .font(.subheadline)

            if recognizer.cues.isEmpty {
                Text("辨識完成的句子會出現在這裡，附上時間戳。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(recognizer.cues) { cue in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(cue.startLabel)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(cue.text)
                                            .font(.body)
                                            .textSelection(.enabled)
                                        if let translation = cue.translation {
                                            Text(translation)
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                                .textSelection(.enabled)
                                        }
                                    }
                                    Spacer()
                                }
                                .id(cue.id)
                            }
                        }
                    }
                    .onChange(of: recognizer.cues.count) { _, _ in
                        if let last = recognizer.cues.last {
                            withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Translation host (iOS 18+)

/// Owns the TranslationSession.Configuration and runs translations.
///
/// A TranslationSession cannot be created directly; SwiftUI vends one
/// through the `.translationTask` modifier, which runs its closure
/// when the configuration is set and again whenever it is invalidated.
/// This invisible view exists so the iOS 18-only configuration type
/// never appears in ContentView (the app's deployment target is
/// iOS 17). ContentView increments `token` when there is new text;
/// this view invalidates the configuration to re-run the task, which
/// batch-translates every pending cue plus the current interim text.
///
/// The first run for a language pair calls `prepareTranslation()`,
/// which asks the user to download the on-device language packs if
/// they are not installed yet. If that (or a translation) fails, the
/// pair is not retried until the languages change or translation is
/// toggled off and on, so a declined download does not prompt again
/// for every sentence. Captions are unaffected either way.
@available(iOS 18.0, *)
private struct TranslationHost: View {
    let sourceCode: String
    let targetCode: String
    let token: Int
    let pendingCues: [(id: UUID, text: String)]
    let interimText: String
    let onCueTranslation: @MainActor (UUID, String) -> Void
    let onInterimTranslation: @MainActor (String, String) -> Void
    let onStatus: @MainActor (String?) -> Void

    @State private var configuration: TranslationSession.Configuration?
    @State private var preparedPair = ""
    @State private var failedPair = ""

    private var pairKey: String { "\(sourceCode)->\(targetCode)" }

    var body: some View {
        Color.clear
            .onAppear { restartConfiguration() }
            .onChange(of: pairKey) { _, _ in
                failedPair = ""
                restartConfiguration()
            }
            .onChange(of: token) { _, _ in
                if configuration == nil {
                    restartConfiguration()
                } else {
                    configuration?.invalidate()
                }
            }
            .translationTask(configuration) { session in
                await run(session)
            }
    }

    private func restartConfiguration() {
        configuration = TranslationSession.Configuration(
            source: Locale.Language(identifier: sourceCode),
            target: Locale.Language(identifier: targetCode))
    }

    private func run(_ session: TranslationSession) async {
        guard failedPair != pairKey else { return }

        // Prompt for the language-pack download up front, once per
        // pair, even before anything has been recognised.
        if preparedPair != pairKey {
            do {
                try await session.prepareTranslation()
                preparedPair = pairKey
            } catch {
                guard !Task.isCancelled else { return }
                failedPair = pairKey
                await MainActor.run {
                    onStatus("翻譯語言包尚未下載或此語言組合不受支援。字幕不受影響；下載後把「即時翻譯」關閉再開啟即可重試。")
                }
                return
            }
        }

        let interim = interimText.trimmingCharacters(in: .whitespacesAndNewlines)
        var requests = pendingCues.map {
            TranslationSession.Request(sourceText: $0.text,
                                       clientIdentifier: $0.id.uuidString)
        }
        if !interim.isEmpty {
            requests.append(TranslationSession.Request(sourceText: interim,
                                                       clientIdentifier: "interim"))
        }
        guard !requests.isEmpty else {
            await MainActor.run { onStatus(nil) }
            return
        }

        // `translate(batch:)` is an AsyncThrowingSequence of Response
        // values (not Result); a failure throws out of the loop.
        var anyFailure = false
        do {
            for try await response in session.translate(batch: requests) {
                let identifier = response.clientIdentifier
                let translated = response.targetText
                await MainActor.run {
                    if identifier == "interim" {
                        onInterimTranslation(interim, translated)
                    } else if let identifier, let id = UUID(uuidString: identifier) {
                        onCueTranslation(id, translated)
                    }
                }
            }
        } catch {
            // A newer token invalidates (cancels) this task; that
            // is not an error and must not block the pair.
            if Task.isCancelled { return }
            anyFailure = true
        }
        guard !Task.isCancelled else { return }
        if anyFailure {
            failedPair = pairKey
            await MainActor.run {
                onStatus("翻譯失敗（語言包可能未下載，或此語言組合不受支援）。字幕不受影響；把「即時翻譯」關閉再開啟即可重試。")
            }
        } else {
            await MainActor.run { onStatus(nil) }
        }
    }
}

#Preview {
    ContentView()
}
