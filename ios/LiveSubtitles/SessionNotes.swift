import Foundation
import SwiftUI
import UIKit

/// One key point extracted from the session transcript (a whole
/// finalised cue, kept verbatim with its timestamp).
struct SessionKeyPoint: Identifiable {
    let cueID: UUID
    let startLabel: String
    let text: String
    let translation: String?

    var id: UUID { cueID }
}

/// One follow-up task detected in the session transcript. `marker`
/// is the action phrase that triggered the detection, shown in the
/// UI so the rule that fired is never a mystery.
struct SessionTask: Identifiable {
    let cueID: UUID
    let startLabel: String
    let text: String
    let translation: String?
    let marker: String

    var id: UUID { cueID }
}

/// Rule-based session notes for the Captions tab: 本次談話重點
/// (key points) and 後續任務 (follow-up tasks), extracted from the
/// finalised cues of the shared session transcript. Deliberately
/// basic — no LLM — and labelled 基本擷取 in the UI, like the Learn
/// tab's collocations. Everything runs on-device and recomputes
/// whenever a cue finalises or a translation lands, so the panels
/// update live while listening and again on stop.
///
/// Key points are extractive: whole cues are scored and the best
/// few are shown in chronological order. The score combines
/// - content-word frequency: cues using words that recur across
///   the session (document frequency, capped) score higher;
/// - marker phrases ("important", "key point", "remember",
///   重點， 結論， 記得， "importante", "ricordate", ...), the
///   strongest signal;
/// - position: opening cues get a small bonus, and once listening
///   has stopped the closing cues do too;
/// - length: a moderate-length cue is preferred over a fragment
///   or a ramble; containing a digit (a date, price, quantity)
///   adds a little; a bare question is penalised.
/// Near-duplicates (content-word Jaccard similarity above 0.55)
/// are dropped so the same point is not listed twice.
///
/// Tasks require an explicit action marker, to limit false
/// positives: English "need to / should / must / remember to /
/// don't forget / deadline / by <weekday> ...", Chinese
/// 需要 / 必須 / 記得 / 別忘了 / 截止 / 明天之前 ... (a bare 要 is
/// deliberately not enough — 我要咖啡 is not a task; 要完成 / 要交
/// style compounds are), Italian "devo / dobbiamo / ricordati /
/// non dimenticare / entro domani ...". "should be" / "must be"
/// (inference, not obligation) are excluded. One task per cue,
/// exact duplicates removed.
///
/// Known limits: interim (not yet finalised) text is not analysed,
/// a point spread across several short cues may be missed, and
/// marker-based detection both misses tasks phrased without a
/// marker and occasionally flags a non-task ("you should see
/// this"). The verbatim cue plus timestamp is always shown so the
/// original wording can be checked.
enum SessionNotesExtractor {

    // MARK: - Tokenising

    /// Small stopword list (English / Italian fillers and function
    /// words), mirroring the Learn tab's approach. Only needs to
    /// keep the most frequent function words from dominating.
    private static let stopwords: Set<String> = [
        // English
        "the", "and", "for", "are", "but", "not", "you", "all", "can",
        "had", "her", "was", "one", "our", "out", "has", "have", "been",
        "were", "they", "this", "that", "with", "from", "what", "when",
        "your", "will", "would", "there", "their", "about", "which",
        "them", "then", "than", "its", "over", "into", "just", "like",
        "very", "also", "because", "should", "really", "yeah", "okay",
        "well", "right", "actually", "basically", "hello", "thanks",
        "thank", "please", "yes", "now", "here", "there", "going",
        // Italian
        "che", "di", "il", "lo", "la", "le", "gli", "un", "uno", "una",
        "del", "dello", "della", "dei", "delle", "nel", "nella", "con",
        "per", "sono", "sei", "siamo", "siete", "era", "erano", "non",
        "più", "anche", "come", "questo", "questa", "quello", "quella",
        "allora", "ecco", "cioè", "grazie", "prego", "ciao",
        "buongiorno", "buonasera", "bene", "molto", "questo",
    ]

    /// Chinese function characters: a character bigram containing
    /// one of these is not treated as a content word, so 的重點
    /// yields 重點 and 我們明天 yields 明天.
    private static let cjkParticles: Set<Character> = [
        "的", "了", "是", "我", "在", "和", "有", "這", "那", "個",
        "們", "嗎", "呢", "吧", "啊", "就", "都", "也", "還", "很",
        "到", "去", "來", "上", "中", "下", "裡", "外", "前", "後",
        "你", "他", "她", "它", "不", "沒", "會", "可", "以", "對",
    ]

    private static let cjkStopBigrams: Set<String> = [
        "謝謝", "你好", "早安", "晚安", "再見", "拜拜", "不好",
        "意思", "謝謝你", "沒關係", "對不起",
    ]

    private static func isCJK(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)       // Han
                || (0x3040...0x30FF).contains(scalar.value) // Hiragana / Katakana
                || (0xAC00...0xD7AF).contains(scalar.value) // Hangul
        }
    }

    /// Content tokens of a cue: Latin words of 3+ letters that are
    /// not stopwords, plus Chinese/Japanese/Korean character
    /// bigrams (those scripts have no spaces to split on).
    static func contentTokens(in text: String) -> [String] {
        var tokens: [String] = []
        var latin = ""
        var cjk: [Character] = []

        func flushLatin() {
            if latin.count >= 3 && !stopwords.contains(latin) {
                tokens.append(latin)
            }
            latin = ""
        }
        func flushCJK() {
            if cjk.count == 1 {
                if !cjkParticles.contains(cjk[0]) {
                    tokens.append(String(cjk))
                }
            } else if cjk.count >= 2 {
                for i in 0..<(cjk.count - 1) {
                    let pair = [cjk[i], cjk[i + 1]]
                    let bigram = String(pair)
                    if !pair.contains(where: { cjkParticles.contains($0) })
                        && !cjkStopBigrams.contains(bigram) {
                        tokens.append(bigram)
                    }
                }
            }
            cjk = []
        }

        for character in text.lowercased() {
            if isCJK(character) {
                flushLatin()
                cjk.append(character)
            } else if character.isLetter {
                flushCJK()
                latin.append(character)
            } else {
                flushLatin()
                flushCJK()
            }
        }
        flushLatin()
        flushCJK()
        return tokens
    }

    // MARK: - Marker matching

    /// Normalised form for Latin phrase matching: lowercased, every
    /// character that is not a letter, digit or apostrophe becomes
    /// a space, padded with spaces so a phrase can be matched on
    /// word boundaries ("must" must not fire inside "mustard").
    private static func normalizedLatin(_ text: String) -> String {
        var result = " "
        for character in text.lowercased() {
            if character.isLetter || character.isNumber || character == "'" {
                result.append(character)
            } else {
                result.append(" ")
            }
        }
        result += " "
        return result
    }

    /// Whether `marker` occurs in `text`. Markers containing CJK
    /// characters match as substrings; Latin markers match on word
    /// boundaries.
    private static func contains(marker: String, in text: String,
                                 normalized: String) -> Bool {
        if marker.contains(where: { isCJK($0) }) {
            return text.contains(marker)
        }
        return normalized.contains(" " + marker + " ")
    }

    private static func markersPresent(_ markers: [String], in text: String,
                                       normalized: String) -> [String] {
        markers.filter { contains(marker: $0, in: text, normalized: normalized) }
    }

    // MARK: - Key points （本次談話重點）

    private static let keyPointMarkers: [String] = [
        // English
        "important", "key point", "main point", "key takeaway",
        "remember", "note that", "conclusion", "in conclusion",
        "in summary", "to sum up", "the point is", "make sure",
        "deadline", "essential", "crucial",
        // Chinese
        "重點", "結論", "總結", "重要", "記得", "注意", "關鍵",
        "務必", "千萬", "提醒",
        // Italian
        "importante", "ricordate", "ricordati", "conclusione",
        "in conclusione", "in sintesi", "fondamentale", "attenzione",
        "da ricordare", "soprattutto", "essenziale",
    ]

    static func keyPoints(from cues: [CaptionCue],
                          sessionEnded: Bool) -> [SessionKeyPoint] {
        guard !cues.isEmpty else { return [] }

        let tokenSets: [Set<String>] = cues.map { Set(contentTokens(in: $0.text)) }
        var documentFrequency: [String: Int] = [:]
        for set in tokenSets {
            for token in set {
                documentFrequency[token, default: 0] += 1
            }
        }

        struct Scored {
            let index: Int
            let score: Double
        }
        var scored: [Scored] = []

        for (index, cue) in cues.enumerated() {
            let trimmed = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 4 else { continue }
            let normalized = normalizedLatin(cue.text)
            let markers = markersPresent(keyPointMarkers, in: cue.text,
                                         normalized: normalized)
            let distinct = tokenSets[index]
            // A fragment with no marker and almost no content words
            // is not a key point.
            guard distinct.count >= 3 || !markers.isEmpty else { continue }

            // Recurring content words: average capped document
            // frequency, scaled mildly by how much content there is.
            let frequencySum = distinct.reduce(0.0) { sum, token in
                sum + Double(min(documentFrequency[token] ?? 1, 4))
            }
            var score = distinct.isEmpty ? 0
                : frequencySum / sqrt(Double(max(1, distinct.count)))
            // Markers are the strongest signal, capped.
            score += Double(min(markers.count, 2)) * 6.0
            // Position: openings frame a conversation; closings
            // (once listening has stopped) often summarise it.
            switch index {
            case 0: score += 1.5
            case 1: score += 1.0
            case 2: score += 0.5
            default: break
            }
            if sessionEnded && index >= cues.count - 2 {
                score += 1.0
            }
            // Length: prefer a substantial sentence over a fragment
            // or a ramble.
            if (25...180).contains(trimmed.count) {
                score += 1.0
            } else if trimmed.count > 260 {
                score -= 1.5
            }
            // Dates, prices and quantities are often the point.
            if trimmed.contains(where: { $0.isNumber }) {
                score += 1.5
            }
            // A bare question is rarely the point itself.
            if markers.isEmpty && (trimmed.hasSuffix("?") || trimmed.hasSuffix("？")) {
                score -= 2.0
            }
            scored.append(Scored(index: index, score: score))
        }

        let limit = cues.count <= 6 ? 3 : min(8, max(4, cues.count / 8))
        let ranked = scored.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.index < b.index
        }

        var selected: [Int] = []
        var seenTexts: Set<String> = []
        for candidate in ranked {
            guard selected.count < limit else { break }
            let cue = cues[candidate.index]
            let normalizedText = cue.text.lowercased()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !seenTexts.contains(normalizedText) else { continue }
            // Drop near-duplicates of an already selected point.
            let candidateTokens = tokenSets[candidate.index]
            let isDuplicate = selected.contains { otherIndex in
                let otherTokens = tokenSets[otherIndex]
                let union = candidateTokens.union(otherTokens).count
                guard union > 0 else { return false }
                let intersection = candidateTokens.intersection(otherTokens).count
                return Double(intersection) / Double(union) > 0.55
            }
            guard !isDuplicate else { continue }
            seenTexts.insert(normalizedText)
            selected.append(candidate.index)
        }

        return selected.sorted().map { index in
            let cue = cues[index]
            return SessionKeyPoint(cueID: cue.id, startLabel: cue.startLabel,
                                   text: cue.text, translation: cue.translation)
        }
    }

    // MARK: - Follow-up tasks （後續任務）

    /// Action markers, longest/most specific first so the marker
    /// shown in the UI is the most informative one that fired.
    private static let taskMarkers: [String] = [
        // English
        "don't forget", "do not forget", "remember to", "need to",
        "needs to", "have to", "has to", "make sure", "action item",
        "follow up", "please send", "please bring", "please confirm",
        "please check", "send me", "bring your", "deadline",
        "due by", "due on", "by tomorrow", "by tonight",
        "by next week", "by monday", "by tuesday", "by wednesday",
        "by thursday", "by friday", "by saturday", "by sunday",
        "to do", "must", "should",
        // Chinese (a bare 要 is not enough; see the type comment)
        "別忘了", "不要忘記", "記得要", "別忘", "記得", "需要",
        "必須", "務必", "截止", "期限", "待辦", "後續任務",
        "要完成", "要提交", "要準備", "要確認", "要寄出", "要帶來",
        "要交", "明天之前", "下週之前", "下周之前", "本週之前",
        "明天要", "下週要", "下周要",
        // Italian
        "non dimenticare", "ricordati di", "ricordate di",
        "ricordati", "ricordate", "dobbiamo", "dovete", "devo",
        "devi", "bisogna", "occorre", "scadenza", "da fare",
        "entro domani", "entro stasera", "entro fine settimana",
        "entro la fine", "entro lunedì", "entro martedì",
        "entro mercoledì", "entro giovedì", "entro venerdì",
        "entro sabato", "entro domenica", "per domani",
    ]

    static func tasks(from cues: [CaptionCue], limit: Int = 30) -> [SessionTask] {
        var result: [SessionTask] = []
        var seenTexts: Set<String> = []
        for cue in cues {
            guard result.count < limit else { break }
            let normalizedText = cue.text.lowercased()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalizedText.isEmpty, !seenTexts.contains(normalizedText)
            else { continue }
            // "should be" / "must be" usually express inference,
            // not an obligation, so they do not count as markers.
            let normalized = normalizedLatin(cue.text)
                .replacingOccurrences(of: " should be ", with: " ")
                .replacingOccurrences(of: " must be ", with: " ")
            guard let marker = taskMarkers.first(where: {
                contains(marker: $0, in: cue.text, normalized: normalized)
            }) else { continue }
            seenTexts.insert(normalizedText)
            result.append(SessionTask(cueID: cue.id, startLabel: cue.startLabel,
                                      text: cue.text, translation: cue.translation,
                                      marker: marker))
        }
        return result
    }

    // MARK: - Copyable plain text

    static func keyPointsText(_ points: [SessionKeyPoint]) -> String {
        var lines = ["本次談話重點（基本擷取）"]
        for point in points {
            lines.append("• [\(point.startLabel)] \(point.text)")
            if let translation = point.translation {
                lines.append("  ↳ \(translation)")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func tasksText(_ tasks: [SessionTask], doneIDs: Set<UUID>) -> String {
        var lines = ["後續任務（基本擷取）"]
        for task in tasks {
            let box = doneIDs.contains(task.cueID) ? "[x]" : "[ ]"
            lines.append("- \(box) [\(task.startLabel)] \(task.text)")
            if let translation = task.translation {
                lines.append("  ↳ \(translation)")
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Panels (shown under the transcript in the Captions tab)

/// Shared header for the session-note panels: the 基本擷取 label
/// plus a copy button with the same feedback pattern as the
/// transcript's copy button.
private struct SessionNotesHeader: View {
    let note: String
    let copyDisabled: Bool
    let onCopy: () -> Void
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(note)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(copied ? "已複製" : "複製") {
                onCopy()
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    copied = false
                }
            }
            .font(.subheadline)
            .disabled(copyDisabled)
        }
    }
}

/// 本次談話重點 panel. Extraction is cached in @State and only
/// recomputed when the cues change (a sentence finalises or a
/// translation lands) or listening stops, so the audio-level
/// meter's frequent updates never re-run it.
struct KeyPointsPanel: View {
    let cues: [CaptionCue]
    let sessionEnded: Bool
    @State private var points: [SessionKeyPoint] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SessionNotesHeader(
                note: "基本擷取：用簡單規則（常見內容詞、重點用語、位置）從已完成句子挑出重點，聆聽中即時更新。結果僅供參考。",
                copyDisabled: points.isEmpty,
                onCopy: {
                    UIPasteboard.general.string =
                        SessionNotesExtractor.keyPointsText(points)
                })

            if points.isEmpty {
                Text("還沒有足夠內容擷取重點。開始聆聽後，重點會出現在這裡。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(points) { point in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                            .font(.body.bold())
                        Text(point.startLabel)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.top, 3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(point.text)
                                .font(.body)
                                .textSelection(.enabled)
                            if let translation = point.translation {
                                Text("↳ " + translation)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .onAppear { refresh() }
        .onChange(of: cues) { _, _ in refresh() }
        .onChange(of: sessionEnded) { _, _ in refresh() }
    }

    private func refresh() {
        points = SessionNotesExtractor.keyPoints(from: cues,
                                                 sessionEnded: sessionEnded)
    }
}

/// 後續任務 panel: detected action items with a tick-done checkbox.
/// Done state lives in ContentView (session state, cleared with
/// the transcript), keyed by cue ID so it survives recomputation.
struct FollowUpTasksPanel: View {
    let cues: [CaptionCue]
    @Binding var doneIDs: Set<UUID>
    @State private var tasks: [SessionTask] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SessionNotesHeader(
                note: "基本擷取：只列出帶有行動用語的句子（need to / 記得 / devo 等），避免誤報。點方框可標記完成。",
                copyDisabled: tasks.isEmpty,
                onCopy: {
                    UIPasteboard.general.string =
                        SessionNotesExtractor.tasksText(tasks, doneIDs: doneIDs)
                })

            if tasks.isEmpty {
                Text("尚未偵測到後續任務。出現 need to、記得、devo 等行動用語時，任務會列在這裡。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(tasks) { task in
                    taskRow(task)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .onAppear { refresh() }
        .onChange(of: cues) { _, _ in refresh() }
    }

    private func taskRow(_ task: SessionTask) -> some View {
        let done = doneIDs.contains(task.cueID)
        return HStack(alignment: .top, spacing: 8) {
            Button {
                if done {
                    doneIDs.remove(task.cueID)
                } else {
                    doneIDs.insert(task.cueID)
                }
            } label: {
                Image(systemName: done ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(done ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "標記為未完成" : "標記為完成")

            Text(task.startLabel)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.top, 3)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.text)
                    .font(.body)
                    .strikethrough(done)
                    .foregroundStyle(done ? Color.secondary : Color.primary)
                    .textSelection(.enabled)
                if let translation = task.translation {
                    Text("↳ " + translation)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Text("偵測用語：\(task.marker)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.gray.opacity(0.15)))
            }
            Spacer(minLength: 0)
        }
    }

    private func refresh() {
        tasks = SessionNotesExtractor.tasks(from: cues)
    }
}

/// 學習素材 panel: a preview of the top collocations from the same
/// session transcript, plus a jump to the 學習 tab for the full
/// list. Listening and the transcript are shared, so jumping
/// mid-session loses nothing.
struct LearnMaterialPanel: View {
    let cues: [CaptionCue]
    let onOpenLearn: () -> Void
    @State private var preview: [CollocationCandidate] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("基本擷取：本次逐字稿中最常見的 collocations 預覽；完整清單在「學習」分頁，用的是同一份逐字稿。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if preview.isEmpty {
                Text("目前還擷取不到 collocations。可以多擷取一些語音再回來看；中文、日文等無空格語言暫時無法用基本擷取分析。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(preview) { candidate in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(candidate.phrase)
                            .font(.body.bold())
                        Spacer()
                        Text("出現 \(candidate.count) 次")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Button(action: onOpenLearn) {
                Label("開啟「學習」分頁", systemImage: "graduationcap.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .onAppear { refresh() }
        .onChange(of: cues) { _, _ in refresh() }
    }

    private func refresh() {
        preview = CollocationExtractor.extract(from: cues, limit: 5)
    }
}
