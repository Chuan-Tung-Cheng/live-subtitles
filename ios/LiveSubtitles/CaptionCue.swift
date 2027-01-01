import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// One finalised piece of speech, with times relative to when listening started.
struct CaptionCue: Identifiable, Equatable {
    let id = UUID()
    let start: TimeInterval
    let end: TimeInterval
    let text: String
    /// Translation of `text`, filled in asynchronously when real-time
    /// translation is on; nil until it arrives (or if it is off).
    var translation: String?
    /// Direction context captured when the cue was recognised, so a
    /// two-way conversation keeps each sentence's own source/target
    /// pair even after the user swaps direction.
    var sourceLanguage: String = ""
    var targetLanguage: String = ""
    var speakerLabel: String = ""

    /// "00:01:23" style timestamp for the on-screen transcript.
    var startLabel: String { CaptionCue.clock(start) }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
    }

    /// "00:01:23,456" style timestamp required by the SRT format.
    static func srtTime(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let total = Int(clamped)
        let millis = Int((clamped - Double(total)) * 1000)
        return String(format: "%02d:%02d:%02d,%03d",
                      total / 3600, (total / 60) % 60, total % 60, millis)
    }
}

/// Helpers for turning recognised text into short, readable caption lines.
enum CaptionText {
    /// Split text into short lines. Latin text breaks on word boundaries;
    /// CJK text (no spaces) breaks by character count.
    static func chunk(_ text: String, maxCharacters: Int = 30) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        // CJK scripts do not use spaces, so use a shorter character budget.
        let hasCJK = trimmed.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)   // Han
                || (0x3040...0x30FF).contains(scalar.value) // Hiragana / Katakana
                || (0xAC00...0xD7AF).contains(scalar.value) // Hangul
        }
        let limit = hasCJK ? min(maxCharacters, 16) : maxCharacters

        var lines: [String] = []
        var current = ""
        for word in trimmed.split(separator: " ", omittingEmptySubsequences: true) {
            let piece = String(word)
            if piece.count > limit {
                // A single long run (typical for CJK): hard-split by characters.
                if !current.isEmpty { lines.append(current); current = "" }
                var rest = piece
                while rest.count > limit {
                    lines.append(String(rest.prefix(limit)))
                    rest = String(rest.dropFirst(limit))
                }
                current = rest
            } else if current.isEmpty {
                current = piece
            } else if current.count + 1 + piece.count <= limit {
                current += " " + piece
            } else {
                lines.append(current)
                current = piece
            }
        }
        if !current.isEmpty { lines.append(current) }
        return lines
    }

    /// The latest one or two lines, which is all the caption stage shows.
    static func latestLines(_ text: String, maxCharacters: Int = 30) -> [String] {
        Array(chunk(text, maxCharacters: maxCharacters).suffix(2))
    }
}

/// Builds a plain-text transcript and an SRT subtitle file from cues.
/// When a cue has a translation it is included under the original:
/// an indented "↳" line in plain text, and extra line(s) after the
/// original in SRT (a bilingual cue).
enum TranscriptExporter {
    static func plainText(cues: [CaptionCue]) -> String {
        cues.map { cue in
            let direction = cue.speakerLabel.isEmpty ? "" : " \(cue.speakerLabel)"
            var entry = "[\(cue.startLabel)]\(direction) \(cue.text)"
            if let translation = cue.translation {
                entry += "\n    ↳ \(translation)"
            }
            return entry
        }
        .joined(separator: "\n")
    }

    static func srt(cues: [CaptionCue]) -> String {
        cues.enumerated().map { index, cue in
            // Keep the full sentence in both languages; long speech
            // must not be truncated in the export.
            var lines = CaptionText.chunk(cue.text)
            if let translation = cue.translation {
                lines += CaptionText.chunk(translation)
            }
            let body = lines.joined(separator: "\n")
            let end = max(cue.end, cue.start + 0.5)
            return "\(index + 1)\n\(CaptionCue.srtTime(cue.start)) --> \(CaptionCue.srtTime(end))\n\(body)"
        }
        .joined(separator: "\n\n") + "\n"
    }
}

/// FileDocument wrapper so SwiftUI's file exporter can save the SRT file.
struct SRTDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }

    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let string = String(data: data, encoding: .utf8) {
            text = string
        } else {
            text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

/// The languages offered everywhere in the app (recognition,
/// translation source/target, image OCR), with the mapping to the
/// language codes Apple's Translation framework expects.
enum AppLanguages {
    static let all: [(id: String, label: String)] = [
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

    static func label(for id: String) -> String {
        all.first { $0.id == id }?.label ?? id
    }

    /// Maps a recognition locale to the language code the Translation
    /// framework expects (it distinguishes Chinese by script, and uses
    /// bare language codes for the others).
    static func translationCode(for localeID: String) -> String {
        switch localeID {
        case "zh-TW": return "zh-Hant"
        case "zh-CN": return "zh-Hans"
        default: return String(localeID.prefix(2))
        }
    }
}
