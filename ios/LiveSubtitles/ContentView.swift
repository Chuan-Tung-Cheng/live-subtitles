import SwiftUI
import Translation
import UIKit
import UniformTypeIdentifiers

/// Root view: owns the shared session state (recognizer, transcript,
/// languages, translation) and presents it as four modes (tabs):
///
/// - 字幕 Captions: single-direction listening for quickly
///   recording key points — optional real-time translation
///   (toggle + target picker, no direction buttons) plus
///   rule-based session notes under the transcript: 本次談話重點
///   key points, 後續任務 follow-up tasks and a 學習素材
///   learning-material preview (see SessionNotes.swift).
/// - 翻譯 Translate: two-way conversation, translation always on.
/// - 學習 Learn: basic collocation extraction from the transcript
///   (see LearnView.swift).
/// - 圖片 Image: photo OCR + translation (see ImageOCRView.swift).
///
/// The recognizer lives here, above the TabView, so switching tabs
/// never loses the transcript and never stops listening. Listening
/// deliberately continues across tabs (for example, peeking at Learn
/// mid-conversation); the Learn and Image tabs show a listening
/// banner with a stop button so that is explicit, not a surprise.
struct ContentView: View {
    @StateObject private var recognizer = SpeechRecognizer()
    @State private var selectedTab: AppTab = .captions
    @State private var language = "it-IT"
    @State private var mode: SpeechRecognizer.ListeningMode = .conversation
    @State private var captionSize: Double = 34
    @State private var showSRTExporter = false
    @State private var copied = false

    enum AppTab: Hashable {
        case captions
        case translate
        case learn
        case image
    }

    // Real-time translation (Apple Translation framework, iOS 18+).
    // Translation is always on in the Translate tab (two-way
    // conversation) and optional in the Captions tab (toggle,
    // single-direction listening for recording key points). Both
    // share the same target language, which defaults to
    // Traditional Chinese, and the same translation host.
    @State private var captionsTranslationOn = true
    /// Which session-notes panel is shown under the Captions
    /// transcript: 重點 key points / 任務 tasks / 學習 learn.
    @State private var captionsPanel: CaptionsPanel = .keyPoints
    /// Follow-up tasks ticked done this session (by cue ID);
    /// cleared together with the transcript.
    @State private var doneTaskIDs: Set<UUID> = []

    enum CaptionsPanel: Hashable {
        case keyPoints
        case tasks
        case learn
    }
    /// Two-way conversation direction. `.other` = the other person
    /// speaks (e.g. Italiano -> 繁體中文); `.me` = Albert speaks
    /// (繁體中文 -> Italiano, shown large for the other person).
    @State private var direction: Direction = .other
    @State private var isSwappingDirection = false

    enum Direction {
        case other
        case me
        var speakerLabel: String { self == .other ? "對方說話" : "我說話" }
    }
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

    private var languages: [(id: String, label: String)] { AppLanguages.all }

    /// Programmatic translation (TranslationSession) needs iOS 18;
    /// the app itself still runs on iOS 17 without it.
    private var translationAvailable: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    /// Translation runs while the Translate tab is selected, or
    /// while the Captions tab is selected with its translation
    /// toggle on. Pending cues are not lost when leaving those
    /// tabs: they are translated when translation is active again.
    private var translationActive: Bool {
        selectedTab == .translate
            || (selectedTab == .captions && captionsTranslationOn)
    }

    private func translationCode(for localeID: String) -> String {
        AppLanguages.translationCode(for: localeID)
    }

    private var sameLanguage: Bool {
        translationCode(for: language) == translationCode(for: targetLanguage)
    }

    /// Finalised cues still waiting for a translation in the
    /// *current* direction. Cues from the opposite direction keep
    /// their own pair and are translated when that direction is
    /// active again, never with the wrong source language. Cues
    /// captured with Captions translation off have an empty target
    /// language, so they are never queued for translation.
    private var pendingCues: [(id: UUID, text: String)] {
        recognizer.cues
            .filter {
                $0.translation == nil && !skippedCueIDs.contains($0.id)
                    && $0.sourceLanguage == language
                    && $0.targetLanguage == targetLanguage
            }
            .map { (id: $0.id, text: $0.text) }
    }

    private func languageLabel(_ id: String) -> String {
        AppLanguages.label(for: id)
    }

    private var otherLanguage: String { direction == .other ? language : targetLanguage }
    private var myLanguage: String { direction == .other ? targetLanguage : language }

    /// The direction context stamped onto newly finalised cues.
    /// The Translate tab stamps a speaker label and a target
    /// language; the Captions tab stamps a target language (but
    /// no speaker label — it is single-direction listening) only
    /// while its translation toggle is on; the other tabs stamp
    /// plain captions.
    private func captionContext(for tab: AppTab)
        -> (source: String, target: String, speakerLabel: String) {
        if tab == .translate {
            return (language, targetLanguage, direction.speakerLabel)
        }
        if tab == .captions && captionsTranslationOn {
            return (language, targetLanguage, "")
        }
        return (language, "", "")
    }

    private func syncCaptionContext(for tab: AppTab? = nil) {
        let context = captionContext(for: tab ?? selectedTab)
        recognizer.configureCaptionContext(
            source: context.source, target: context.target,
            speakerLabel: context.speakerLabel)
    }

    /// Swaps conversation direction: recognition language and
    /// translation target trade places, recognition restarts in the
    /// new language, and the transcript (with direction markers and
    /// existing translations) is kept. Also selects conversation
    /// listening mode, since that is the travel use. Translation is
    /// already on because this is only reachable from the Translate
    /// tab.
    private func setDirection(_ newDirection: Direction) {
        guard newDirection != direction else { return }
        // Save any half-sentence under the old direction first.
        recognizer.flushInterimNow()
        let oldSource = language
        let oldTarget = targetLanguage
        isSwappingDirection = true
        direction = newDirection
        language = oldTarget
        targetLanguage = oldSource
        syncCaptionContext()
        interimDebounce?.cancel()
        lastInterimRequested = ""
        translationStatus = nil
        if mode != .conversation { mode = .conversation }
        translationToken += 1
        DispatchQueue.main.async { isSwappingDirection = false }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            captionsTab
                .tabItem { Label("字幕", systemImage: "captions.bubble") }
                .tag(AppTab.captions)
            translateTab
                .tabItem { Label("翻譯", systemImage: "globe") }
                .tag(AppTab.translate)
            LearnView(cues: recognizer.cues,
                      isListening: recognizer.isListening,
                      onStopListening: { recognizer.stop() })
                .tabItem { Label("學習", systemImage: "graduationcap.fill") }
                .tag(AppTab.learn)
            ImageOCRView(isListening: recognizer.isListening,
                         onStopListening: { recognizer.stop() })
                .tabItem { Label("圖片", systemImage: "photo.fill") }
                .tag(AppTab.image)
        }
        // Invisible host that owns the TranslationSession; see below.
        // Mounted only while translation is active (Translate tab,
        // or Captions tab with its toggle on), so leaving and
        // returning — or toggling Captions translation off and on —
        // also resets a failed language pair (the retry path).
        .overlay { translationHost }
        .onAppear {
            recognizer.refreshAvailableInputs()
            syncCaptionContext()
        }
        .onChange(of: selectedTab) { oldTab, newTab in
            // Switching tabs never stops listening and never clears
            // the transcript. If the cue-stamping context changes
            // (entering or leaving Translate, or Captions with its
            // translation toggle on), save any half-sentence
            // under the old context first so its speaker label and
            // language pair stay correct.
            let oldContext = captionContext(for: oldTab)
            let newContext = captionContext(for: newTab)
            if oldContext.source != newContext.source
                || oldContext.target != newContext.target
                || oldContext.speakerLabel != newContext.speakerLabel {
                recognizer.flushInterimNow()
            }
            syncCaptionContext(for: newTab)
            if translationActive {
                // Translate anything captured while away, plus the
                // current interim sentence.
                lastInterimRequested = ""
                translationStatus = nil
                translationToken += 1
                scheduleInterimTranslation(for: recognizer.interimText)
            } else {
                interimDebounce?.cancel()
            }
        }
        .onChange(of: captionsTranslationOn) { _, isOn in
            // Save any half-sentence under the old context first
            // (the recognizer still holds it), then stamp new
            // sentences with the new one. Sentences captured while
            // the toggle was off stay untranslated.
            recognizer.flushInterimNow()
            syncCaptionContext()
            lastInterimRequested = ""
            translationStatus = nil
            if isOn && translationActive {
                translationToken += 1
                scheduleInterimTranslation(for: recognizer.interimText)
            } else {
                interimDebounce?.cancel()
            }
        }
        .onChange(of: language) { _, newValue in
            recognizer.setLanguage(newValue)
            syncCaptionContext()
            if !isSwappingDirection {
                // Manual source change: keep existing translations and
                // the last interim translation on screen (no blanking);
                // pending cues are filtered by their own language pair.
                lastInterimRequested = ""
                translationStatus = nil
                if translationActive { translationToken += 1 }
            }
        }
        .onChange(of: mode) { _, newValue in
            recognizer.setMode(newValue)
        }
        .onChange(of: targetLanguage) { _, _ in
            syncCaptionContext()
            if !isSwappingDirection {
                // Existing cue translations belong to their own
                // direction pair; keep them. Only new speech uses
                // the new target.
                lastInterimRequested = ""
                translationStatus = nil
                if translationActive { translationToken += 1 }
            }
        }
        .onChange(of: recognizer.cues.count) { _, _ in
            // A sentence just finalised: translate it (and anything
            // else still pending) straight away. Keep the interim
            // translation visible as a fallback until the final
            // translation lands, so the stage never blanks.
            interimDebounce?.cancel()
            lastInterimRequested = ""
            if translationActive { translationToken += 1 }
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

    // MARK: - Captions tab (single-direction listening + session notes)

    private var captionsTab: some View {
        NavigationStack {
            GeometryReader { geometry in
                VStack(spacing: 12) {
                    // Captions stay primary: the stage is fixed at
                    // the top (taller when bilingual), everything
                    // else scrolls below it.
                    captionStage(showTranslation: captionsTranslationOn,
                                 showSpeaker: false)
                        .frame(height: geometry.size.height
                               * (captionsTranslationOn ? 0.40 : 0.32))
                    startRow
                    ScrollView {
                        VStack(spacing: 16) {
                            captionsTranslationControls
                            commonControls
                            Divider()
                            transcriptSection
                            Divider()
                            captionsNotesSection
                        }
                        .padding(.bottom, 8)
                    }
                }
                .padding()
            }
            .navigationTitle("字幕")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Captions translation controls: a toggle plus the target
    /// picker (shared with the Translate tab, default 繁體中文）.
    /// No direction buttons — this tab is single-direction
    /// listening for quickly recording key points; two-way
    /// conversation lives in the 翻譯 tab.
    private var captionsTranslationControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Toggle("即時翻譯", isOn: $captionsTranslationOn)
                    .font(.subheadline)
                    .fixedSize()
                if captionsTranslationOn {
                    Text("目標")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Picker("目標語言", selection: $targetLanguage) {
                        ForEach(languages, id: \.id) { option in
                            Text(option.label).tag(option.id)
                        }
                    }
                    .pickerStyle(.menu)
                }
                Spacer()
            }
            if captionsTranslationOn {
                translationStatusNotes
                Text("單向聆聽翻譯，方便快速記錄重點；開啟後的新句子才會翻譯。雙向對話請用「翻譯」分頁。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// Session notes under the Captions transcript, as segmented
    /// sub-tabs: 本次談話重點 / 後續任務 / 學習素材. They read the
    /// shared session transcript, so they work while listening
    /// and after stopping (see SessionNotes.swift).
    private var captionsNotesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("本次紀錄", selection: $captionsPanel) {
                Text("重點").tag(CaptionsPanel.keyPoints)
                Text("任務").tag(CaptionsPanel.tasks)
                Text("學習").tag(CaptionsPanel.learn)
            }
            .pickerStyle(.segmented)

            switch captionsPanel {
            case .keyPoints:
                KeyPointsPanel(cues: recognizer.cues,
                               sessionEnded: !recognizer.isListening)
            case .tasks:
                FollowUpTasksPanel(cues: recognizer.cues,
                                   doneIDs: $doneTaskIDs)
            case .learn:
                LearnMaterialPanel(cues: recognizer.cues,
                                   onOpenLearn: { selectedTab = .learn })
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    // MARK: - Translate tab (two-way conversation, translation on)

    private var translateTab: some View {
        NavigationStack {
            GeometryReader { geometry in
                VStack(spacing: 12) {
                    // The caption stage gets roughly the top half of
                    // the screen, so original and translation are
                    // both large and readable.
                    captionStage(showTranslation: true, showSpeaker: true)
                        .frame(height: geometry.size.height * 0.44)
                    directionControls
                    startButton
                    ScrollView {
                        VStack(spacing: 16) {
                            languagePairControls
                            commonControls
                            Divider()
                            transcriptSection
                        }
                        .padding(.bottom, 8)
                    }
                }
                .padding()
            }
            .navigationTitle("翻譯")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Interim translation, tuned for long sentences: a stable
    /// prefix (up to clause punctuation, or a chunk of a long
    /// interim) is sent almost immediately, and otherwise interim
    /// text is translated after only a 350 ms pause. The previous
    /// translation stays on screen until the new one arrives, so
    /// the stage never blanks mid-sentence.
    private func scheduleInterimTranslation(for text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard translationActive, !sameLanguage else { return }

        let stable = stablePrefix(of: trimmed)
        let urgent = stable.count >= 12 && stable != lastInterimRequested
            && stable.count - lastInterimRequested.count >= 6
        let requestText = urgent ? stable : trimmed
        guard requestText != lastInterimRequested else { return }

        interimDebounce?.cancel()
        let delay: UInt64 = urgent ? 120_000_000 : 350_000_000
        interimDebounce = Task { @MainActor in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled else { return }
            lastInterimRequested = requestText
            translationToken += 1
        }
    }

    /// The part of a growing interim sentence that is unlikely to
    /// change: everything up to the last clause punctuation, or a
    /// word-boundary chunk once the sentence gets long.
    private func stablePrefix(of text: String) -> String {
        let punctuation: Set<Character> = [".", ",", ";", ":", "!", "?",
                                           "。", "，", "；", "：", "！", "？"]
        if let index = text.lastIndex(where: { punctuation.contains($0) }),
           text.distance(from: text.startIndex, to: index) >= 10 {
            return String(text[...index])
        }
        let limit = text.contains(" ") ? 48 : 24
        guard text.count > limit else { return "" }
        let head = String(text.prefix(limit))
        if let space = head.lastIndex(of: " ") {
            return String(head[..<space])
        }
        return head
    }

    @ViewBuilder
    private var translationHost: some View {
        if translationActive, !sameLanguage, #available(iOS 18.0, *) {
            TranslationHost(
                sourceCode: translationCode(for: language),
                targetCode: translationCode(for: targetLanguage),
                token: translationToken,
                pendingCues: pendingCues,
                interimText: lastInterimRequested,
                onCueTranslation: { id, text in
                    recognizer.setTranslation(text, for: id)
                },
                onInterimTranslation: { source, text in
                    interimTranslationSource = source
                    interimTranslation = text
                },
                onStatus: { translationStatus = $0 },
                retryHint: selectedTab == .captions
                    ? "關閉再開啟「即時翻譯」即可重試。"
                    : "切換到其他分頁再回到「翻譯」即可重試。"
            )
            .allowsHitTesting(false)
        }
    }

    // MARK: - Caption stage (large original, plus translation when on)

    /// `showSpeaker` is true only in the Translate tab, where the
    /// direction label is shown and the translation is largest
    /// when Albert is the speaker; Captions is single-direction
    /// listening, so it shows neither.
    private func captionStage(showTranslation: Bool, showSpeaker: Bool) -> some View {
        let showingInterim = !recognizer.interimText.isEmpty
        let sourceText = showingInterim ? recognizer.interimText : (recognizer.cues.last?.text ?? "")

        // Translation under the original. While a newer translation
        // is still being computed, the previous one stays visible
        // instead of blanking; a finalised cue falls back to the
        // interim translation until its own translation lands.
        let translationText: String = {
            guard showTranslation, !sameLanguage else { return "" }
            if showingInterim { return interimTranslation }
            return recognizer.cues.last?.translation ?? interimTranslation
        }()
        // When Albert is speaking (Translate tab), the translation
        // is what he shows the other person, so it is the largest
        // text on screen.
        let translationSize = showSpeaker && direction == .me
            ? captionSize * 1.05
            : max(20, captionSize * 0.92)
        let headerLabel = showSpeaker
            ? direction.speakerLabel + " · " + languageLabel(language)
            : languageLabel(language)
        let emptyText = recognizer.isListening ? "等待語音…"
            : (showSpeaker || mode == .conversation
                ? "按「開始」後開始對話" : "按「開始」後播放影片")

        return ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.black)
            if sourceText.isEmpty {
                Text(emptyText)
                    .font(.system(size: 20))
                    .foregroundStyle(.gray)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(headerLabel)
                                .font(.caption.bold())
                                .foregroundStyle(.gray)
                            Text(sourceText)
                                .font(.system(size: captionSize, weight: .semibold))
                                .italic(showingInterim)
                                .foregroundStyle(showingInterim ? Color.yellow : Color.white)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if !translationText.isEmpty {
                                Divider().background(Color.gray.opacity(0.5))
                                Text("翻譯 · " + languageLabel(targetLanguage))
                                    .font(.caption.bold())
                                    .foregroundStyle(.gray)
                                Text(translationText)
                                    .font(.system(size: translationSize, weight: .semibold))
                                    .foregroundStyle(Color.cyan)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Color.clear.frame(height: 1).id("captionBottom")
                        }
                        .padding()
                    }
                    .onChange(of: sourceText) { _, _ in
                        proxy.scrollTo("captionBottom", anchor: .bottom)
                    }
                    .onChange(of: translationText) { _, _ in
                        proxy.scrollTo("captionBottom", anchor: .bottom)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Two-way direction controls (Translate tab)

    private var directionControls: some View {
        HStack(spacing: 12) {
            directionButton(
                title: "對方說話",
                subtitle: "\(languageLabel(otherLanguage)) → \(languageLabel(myLanguage))",
                systemImage: "person.wave.2.fill",
                selected: direction == .other
            ) { setDirection(.other) }

            Button {
                setDirection(direction == .other ? .me : .other)
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.title3.bold())
                    .padding(10)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("交換說話方向")

            directionButton(
                title: "我說話",
                subtitle: "\(languageLabel(myLanguage)) → \(languageLabel(otherLanguage))",
                systemImage: "mic.fill",
                selected: direction == .me
            ) { setDirection(.me) }
        }
    }

    private func directionButton(title: String, subtitle: String,
                                 systemImage: String, selected: Bool,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Label(title, systemImage: systemImage)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .tint(selected ? .accentColor : Color.secondary.opacity(0.35))
    }

    private var startButton: some View {
        Button {
            if recognizer.isListening {
                recognizer.stop()
            } else {
                syncCaptionContext()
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
    }

    /// Captions tab start row: start/stop plus the recognition
    /// language picker.
    private var startRow: some View {
        HStack(spacing: 12) {
            startButton
            Picker("語言", selection: $language) {
                ForEach(languages, id: \.id) { option in
                    Text(option.label).tag(option.id)
                }
            }
            .pickerStyle(.menu)
        }
    }

    /// Translate tab source/target pickers (the direction buttons
    /// swap the pair; these change which pair it is) plus the
    /// translation status notes.
    private var languagePairControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("來源")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("來源語言", selection: $language) {
                    ForEach(languages, id: \.id) { option in
                        Text(option.label).tag(option.id)
                    }
                }
                .pickerStyle(.menu)
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                Text("目標")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("目標語言", selection: $targetLanguage) {
                    ForEach(languages, id: \.id) { option in
                        Text(option.label).tag(option.id)
                    }
                }
                .pickerStyle(.menu)
                Spacer()
            }

            translationStatusNotes
        }
    }

    /// Shared translation notes (Captions and Translate tabs):
    /// iOS version, same-language pair, failure status, or the
    /// on-device / language-pack explanation.
    @ViewBuilder
    private var translationStatusNotes: some View {
        if !translationAvailable {
            Text("即時翻譯需要 iOS 18 或以上版本；字幕功能不受影響。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if sameLanguage {
            Text("來源語言與目標語言相同，不會翻譯；請選擇不同語言。")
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

    // MARK: - Shared controls (Captions and Translate tabs)

    private var commonControls: some View {
        VStack(spacing: 12) {
            // Listening mode: 影片 = loudspeaker playback (processing off),
            // 對話 = person nearby (voice processing + software gain).
            Picker("模式", selection: $mode) {
                Text("影片").tag(SpeechRecognizer.ListeningMode.video)
                Text("對話").tag(SpeechRecognizer.ListeningMode.conversation)
            }
            .pickerStyle(.segmented)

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

    // MARK: - Transcript (shared; bilingual when translations exist)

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
                    doneTaskIDs = []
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
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(recognizer.cues) { cue in
                        HStack(alignment: .top, spacing: 8) {
                            Text(cue.startLabel)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                if !cue.speakerLabel.isEmpty {
                                    Text(cue.speakerLabel)
                                        .font(.caption.bold())
                                        .foregroundStyle(.secondary)
                                }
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
                            // (no spacer: transcript lives in the outer scroll view)
                        }
                        .id(cue.id)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// Shown in the Learn and Image tabs while recognition is running,
/// so it is explicit that switching tabs does not stop listening
/// and the transcript keeps growing.
struct ListeningBanner: View {
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color.green)
                .frame(width: 8, height: 8)
            Text("聆聽中：切換分頁不會停止辨識，逐字稿會保留。")
                .font(.footnote)
            Spacer()
            Button("停止", role: .destructive, action: onStop)
                .font(.footnote.bold())
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.green.opacity(0.12)))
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
/// iOS 17). The caller increments `token` when there is new text;
/// this view invalidates the configuration to re-run the task, which
/// batch-translates every pending cue plus the interim text. The
/// Image tab reuses the same host with no pending cues and the OCR
/// text as the "interim" text.
///
/// The first run for a language pair calls `prepareTranslation()`,
/// which asks the user to download the on-device language packs if
/// they are not installed yet. If that (or a translation) fails, the
/// pair is not retried until the languages change or the host view
/// is recreated (leaving and re-entering the Translate tab,
/// toggling Captions translation off and on, or tapping 翻譯 again
/// in the Image tab), so a declined download does
/// not prompt again for every sentence. Captions are unaffected.
@available(iOS 18.0, *)
struct TranslationHost: View {
    let sourceCode: String
    let targetCode: String
    let token: Int
    let pendingCues: [(id: UUID, text: String)]
    let interimText: String
    let onCueTranslation: @MainActor (UUID, String) -> Void
    let onInterimTranslation: @MainActor (String, String) -> Void
    let onStatus: @MainActor (String?) -> Void
    /// How to retry after a failure, shown in the status message.
    var retryHint: String = "切換到其他分頁再回到「翻譯」即可重試。"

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
                    onStatus("翻譯語言包尚未下載或此語言組合不受支援。字幕不受影響；下載後\(retryHint)")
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
                onStatus("翻譯失敗（語言包可能未下載，或此語言組合不受支援）。字幕不受影響；\(retryHint)")
            }
        } else {
            await MainActor.run { onStatus(nil) }
        }
    }
}

#Preview {
    ContentView()
}
