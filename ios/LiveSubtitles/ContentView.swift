import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var recognizer = SpeechRecognizer()
    @State private var language = "en-US"
    @State private var mode: SpeechRecognizer.ListeningMode = .video
    @State private var captionSize: Double = 34
    @State private var showSRTExporter = false
    @State private var copied = false

    private let languages: [(id: String, label: String)] = [
        ("en-US", "English"),
        ("zh-TW", "繁體中文"),
        ("ko-KR", "한국어"),
        ("ja-JP", "日本語"),
        ("zh-CN", "简体中文"),
        ("es-ES", "Español"),
        ("fr-FR", "Français"),
        ("de-DE", "Deutsch"),
    ]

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
        .onAppear {
            recognizer.refreshAvailableInputs()
        }
        .onChange(of: language) { _, newValue in
            recognizer.setLanguage(newValue)
        }
        .onChange(of: mode) { _, newValue in
            recognizer.setMode(newValue)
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

    // MARK: - Caption stage (latest 1-2 rolling lines)

    private var captionStage: some View {
        let showingInterim = !recognizer.interimText.isEmpty
        let sourceText = showingInterim ? recognizer.interimText : (recognizer.cues.last?.text ?? "")
        let lines = CaptionText.latestLines(sourceText)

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
                }
                .padding()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 190)
        .animation(.easeInOut(duration: 0.15), value: lines)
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
                Button("清除", role: .destructive) { recognizer.clearTranscript() }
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
                                    Text(cue.text)
                                        .font(.body)
                                        .textSelection(.enabled)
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

#Preview {
    ContentView()
}
