import Foundation
import SwiftUI

/// One collocation candidate extracted from the session transcript.
struct CollocationCandidate: Identifiable {
    let phrase: String
    let count: Int
    /// First transcript sentence the phrase was found in.
    let sourceSentence: String
    /// Translation of the source sentence, when it has one.
    let translation: String?
    let speakerLabel: String

    var id: String { phrase }
}

/// Lightweight, on-device collocation extraction from the current
/// session transcript. This is deliberately basic — no LLM, no
/// part-of-speech tagging:
///
/// - Tokenise each cue into lowercased words (letters only).
/// - A "content word" is a word of 3+ letters that is not in the
///   small multilingual stopword list below.
/// - Candidates are content-word bigrams ("molto bene") and
///   trigrams whose first and last words are content words, so a
///   stopword may sit in the middle ("cup of coffee",
///   "caffè con latte").
/// - Candidates are ranked by how often they occur in the session;
///   a bigram contained in an equally frequent trigram is dropped
///   so the longer phrase wins.
///
/// Known limits, stated in the UI as 基本擷取 (basic extraction):
/// single-occurrence phrases are shown (labelled with their count)
/// because a short session has no repeats yet, some candidates will
/// be unnatural word pairs, and languages written without spaces
/// (Chinese, Japanese) produce no candidates. LLM-based analysis is
/// planned to replace this later.
enum CollocationExtractor {
    /// Small stopword list covering the app's spaced languages
    /// (English, Italian, Spanish, French, German). Not exhaustive;
    /// it only needs to keep the most frequent function words from
    /// dominating the candidates.
    private static let stopwords: Set<String> = [
        // English
        "the", "and", "for", "are", "but", "not", "you", "all", "can",
        "had", "her", "was", "one", "our", "out", "has", "have", "been",
        "were", "they", "this", "that", "with", "from", "what", "when",
        "your", "will", "would", "there", "their", "about", "which",
        "them", "then", "than", "its", "over", "into", "just", "like",
        "very", "also", "because", "should", "really",
        // Italian
        "che", "di", "il", "lo", "la", "le", "gli", "un", "uno", "una",
        "del", "dello", "della", "dei", "delle", "nel", "nella", "con",
        "per", "sono", "sei", "siamo", "siete", "era", "erano", "non",
        "più", "anche", "come", "ma", "se", "ne", "ci", "si", "mi", "ti",
        "questo", "questa", "quello", "quella",
        // Spanish
        "los", "las", "una", "unos", "unas", "del", "por", "para", "con",
        "que", "los", "está", "están", "como", "más", "pero", "muy",
        // French
        "les", "des", "une", "est", "dans", "que", "qui", "pour", "pas",
        "sur", "plus", "avec", "sont", "aux", "ces", "mais", "très",
        // German
        "der", "die", "das", "und", "ist", "ein", "eine", "nicht", "mit",
        "sich", "des", "auf", "für", "ich", "von", "den", "auch", "als",
        "nach", "wird", "bei", "einer", "einem", "einen", "sehr",
    ]

    private static func isContentWord(_ word: String) -> Bool {
        word.count >= 3 && !stopwords.contains(word)
    }

    /// Lowercased letter-only tokens. Apostrophes split words
    /// ("l'acqua" -> "l", "acqua"), which is acceptable at this
    /// level of extraction.
    private static func tokens(in text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { token in
                !token.isEmpty && token.unicodeScalars.allSatisfy {
                    CharacterSet.letters.contains($0)
                }
            }
    }

    static func extract(from cues: [CaptionCue], limit: Int = 30) -> [CollocationCandidate] {
        var counts: [String: Int] = [:]
        var firstCueIndex: [String: Int] = [:]

        func record(_ phrase: String, cueIndex: Int) {
            counts[phrase, default: 0] += 1
            if firstCueIndex[phrase] == nil {
                firstCueIndex[phrase] = cueIndex
            }
        }

        for (cueIndex, cue) in cues.enumerated() {
            let words = tokens(in: cue.text)
            guard words.count >= 2 else { continue }
            for i in 0..<(words.count - 1) {
                // Bigram: two adjacent content words.
                if isContentWord(words[i]) && isContentWord(words[i + 1]) {
                    record(words[i] + " " + words[i + 1], cueIndex: cueIndex)
                }
                // Trigram: content word at both ends; the middle
                // word may be a stopword ("cup of coffee").
                if i + 2 < words.count,
                   isContentWord(words[i]) && isContentWord(words[i + 2]) {
                    record(words[i] + " " + words[i + 1] + " " + words[i + 2],
                           cueIndex: cueIndex)
                }
            }
        }

        // Drop a bigram when an equally (or more) frequent trigram
        // already contains it, so the longer phrase is shown once.
        let trigrams = counts.filter { $0.key.split(separator: " ").count == 3 }
        let kept = counts.filter { phrase, count in
            guard phrase.split(separator: " ").count == 2 else { return true }
            return !trigrams.contains { trigram, trigramCount in
                trigramCount >= count
                    && (trigram.hasPrefix(phrase + " ") || trigram.hasSuffix(" " + phrase))
            }
        }

        let sorted = kept.sorted { a, b in
            if a.value != b.value { return a.value > b.value }
            let aWords = a.key.split(separator: " ").count
            let bWords = b.key.split(separator: " ").count
            if aWords != bWords { return aWords > bWords }
            return a.key < b.key
        }

        return sorted.prefix(limit).map { phrase, count in
            let cue = cues[firstCueIndex[phrase] ?? 0]
            return CollocationCandidate(
                phrase: phrase,
                count: count,
                sourceSentence: cue.text,
                translation: cue.translation,
                speakerLabel: cue.speakerLabel)
        }
    }
}

/// Learn tab: collocation cards extracted from the shared session
/// transcript. Clearly labelled as basic extraction; LLM analysis
/// is planned for later and is not faked here.
struct LearnView: View {
    let cues: [CaptionCue]
    let isListening: Bool
    let onStopListening: () -> Void

    private var candidates: [CollocationCandidate] {
        CollocationExtractor.extract(from: cues)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isListening {
                        ListeningBanner(onStop: onStopListening)
                    }

                    Text("基本擷取：用簡單規則（逐字稿中常見的內容詞組合）擷取 collocations，LLM 分析之後加入。結果僅供參考，可能包含不自然的組合。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if cues.isEmpty {
                        Text("先在「字幕」或「翻譯」擷取語音，再回來這裡看 collocations。")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 24)
                    } else if candidates.isEmpty {
                        Text("目前的逐字稿還擷取不到 collocations。可以多擷取一些語音再回來看；中文、日文等無空格語言暫時無法用基本擷取分析。")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 24)
                    } else {
                        ForEach(candidates) { candidate in
                            candidateCard(candidate)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("學習")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func candidateCard(_ candidate: CollocationCandidate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(candidate.phrase)
                    .font(.headline)
                Spacer()
                Text("出現 \(candidate.count) 次")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !candidate.speakerLabel.isEmpty {
                Text(candidate.speakerLabel)
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
            Text(candidate.sourceSentence)
                .font(.subheadline)
                .textSelection(.enabled)
            if let translation = candidate.translation {
                Text("↳ " + translation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.gray.opacity(0.12)))
    }
}
