import CoreTransferable
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import Vision

/// Image tab: pick a photo from the library (menu, sign, notice),
/// recognise its text on-device with Vision, then translate it with
/// the same Apple Translation host the Translate tab uses.
///
/// Photo library only for now — no camera capture, so no camera
/// permission is needed. PhotosPicker itself runs out of process and
/// needs no photo-library permission either; the usage description
/// in the project settings is there for completeness.
struct ImageOCRView: View {
    let isListening: Bool
    let onStopListening: () -> Void

    @State private var selectedItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var recognizedText = ""
    @State private var isRecognizing = false
    @State private var ocrStatus: String?
    @State private var sourceLanguage = "it-IT"
    @State private var targetLanguage = "zh-TW"
    @State private var translatedText = ""
    @State private var translationStatus: String?
    /// Text handed to the translation host; set when 翻譯 is tapped.
    @State private var textToTranslate = ""
    /// Bumped on every 翻譯 tap; also used as the host's identity so
    /// each tap recreates it and a previously failed language pair
    /// can be retried.
    @State private var translationHostGeneration = 0
    @State private var showTranslationHost = false
    @State private var copied = false

    private var translationAvailable: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    private var sameLanguage: Bool {
        AppLanguages.translationCode(for: sourceLanguage)
            == AppLanguages.translationCode(for: targetLanguage)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isListening {
                        ListeningBanner(onStop: onStopListening)
                    }

                    PhotosPicker(selection: $selectedItem, matching: .images) {
                        Label("選擇圖片", systemImage: "photo.on.rectangle")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)

                    Text("從相簿選一張照片（例如菜單、招牌），文字辨識在裝置上進行。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if let selectedImage {
                        Image(uiImage: selectedImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    if isRecognizing {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("辨識中…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let ocrStatus {
                        Text(ocrStatus)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }

                    if !recognizedText.isEmpty {
                        HStack {
                            Text("辨識結果（可修改）")
                                .font(.headline)
                            Spacer()
                            Button(copied ? "已複製" : "複製") {
                                UIPasteboard.general.string = recognizedText
                                copied = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    copied = false
                                }
                            }
                            .font(.subheadline)
                        }

                        TextEditor(text: $recognizedText)
                            .font(.body)
                            .frame(minHeight: 110)
                            .padding(6)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.gray.opacity(0.35)))

                        languagePairControls

                        Button {
                            textToTranslate = recognizedText
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            translatedText = ""
                            translationStatus = nil
                            translationHostGeneration += 1
                            showTranslationHost = true
                        } label: {
                            Label("翻譯", systemImage: "globe")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!translationAvailable || sameLanguage
                                  || recognizedText.trimmingCharacters(
                                        in: .whitespacesAndNewlines).isEmpty)

                        if !translationAvailable {
                            Text("翻譯需要 iOS 18 或以上版本；文字辨識不受影響。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else if sameLanguage {
                            Text("來源語言與目標語言相同，不會翻譯；請選擇不同語言。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else if let translationStatus {
                            Text(translationStatus)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }

                        if !translatedText.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("翻譯 · " + AppLanguages.label(for: targetLanguage))
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                Text(translatedText)
                                    .font(.title3)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(Color.cyan.opacity(0.12)))
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("圖片")
            .navigationBarTitleDisplayMode(.inline)
        }
        .overlay { translationHost }
        .onChange(of: selectedItem) { _, newItem in
            load(item: newItem)
        }
        .onChange(of: sourceLanguage) { _, _ in
            // A different source language means the old translation
            // no longer matches; the recognised text is kept, and
            // re-recognition is not automatic (pick the photo again
            // to re-run OCR with the new language hint).
            translatedText = ""
            translationStatus = nil
        }
        .onChange(of: targetLanguage) { _, _ in
            translatedText = ""
            translationStatus = nil
        }
    }

    private var languagePairControls: some View {
        HStack(spacing: 8) {
            Text("來源")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Picker("來源語言", selection: $sourceLanguage) {
                ForEach(AppLanguages.all, id: \.id) { option in
                    Text(option.label).tag(option.id)
                }
            }
            .pickerStyle(.menu)
            Button {
                let oldSource = sourceLanguage
                sourceLanguage = targetLanguage
                targetLanguage = oldSource
            } label: {
                Image(systemName: "arrow.left.arrow.right")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("交換來源與目標語言")
            Text("目標")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Picker("目標語言", selection: $targetLanguage) {
                ForEach(AppLanguages.all, id: \.id) { option in
                    Text(option.label).tag(option.id)
                }
            }
            .pickerStyle(.menu)
            Spacer()
        }
    }

    @ViewBuilder
    private var translationHost: some View {
        if showTranslationHost, !sameLanguage, #available(iOS 18.0, *) {
            TranslationHost(
                sourceCode: AppLanguages.translationCode(for: sourceLanguage),
                targetCode: AppLanguages.translationCode(for: targetLanguage),
                token: translationHostGeneration,
                pendingCues: [],
                interimText: textToTranslate,
                onCueTranslation: { _, _ in },
                onInterimTranslation: { _, text in translatedText = text },
                onStatus: { translationStatus = $0 },
                retryHint: "再按一次「翻譯」即可重試。"
            )
            .id(translationHostGeneration)
            .allowsHitTesting(false)
        }
    }

    // MARK: - Photo loading and OCR

    private func load(item: PhotosPickerItem?) {
        guard let item else { return }
        Task { @MainActor in
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                ocrStatus = "無法讀取這張圖片，請換一張試試。"
                return
            }
            selectedImage = image
            recognizedText = ""
            translatedText = ""
            ocrStatus = nil
            isRecognizing = true
            recognize(image: image, language: sourceLanguage)
        }
    }

    private func recognize(image: UIImage, language: String) {
        guard let cgImage = image.cgImage else {
            isRecognizing = false
            ocrStatus = "無法讀取這張圖片，請換一張試試。"
            return
        }
        // The CGImage itself is not rotated; pass the photo's
        // orientation so portrait photos are recognised upright.
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        DispatchQueue.global(qos: .userInitiated).async {
            let text = Self.recognizeText(cgImage: cgImage,
                                          orientation: orientation,
                                          language: language)
            DispatchQueue.main.async {
                isRecognizing = false
                if text.isEmpty {
                    ocrStatus = "沒有辨識到文字。請換一張更清楚、文字更大的圖片，或確認來源語言是否正確。"
                } else {
                    recognizedText = text
                }
            }
        }
    }

    /// Runs Vision text recognition. First tries the selected
    /// language as a hint; if Vision rejects that language, retries
    /// with automatic language detection. Returns "" when no text
    /// is found or recognition fails.
    private nonisolated static func recognizeText(
        cgImage: CGImage,
        orientation: CGImagePropertyOrientation,
        language: String
    ) -> String {
        let hinted = VNRecognizeTextRequest()
        hinted.recognitionLevel = .accurate
        hinted.usesLanguageCorrection = true
        hinted.recognitionLanguages = [visionLanguageCode(for: language)]
        if let text = try? perform(hinted, cgImage: cgImage, orientation: orientation) {
            return text
        }
        let automatic = VNRecognizeTextRequest()
        automatic.recognitionLevel = .accurate
        automatic.usesLanguageCorrection = true
        automatic.automaticallyDetectsLanguage = true
        return (try? perform(automatic, cgImage: cgImage, orientation: orientation)) ?? ""
    }

    private nonisolated static func perform(
        _ request: VNRecognizeTextRequest,
        cgImage: CGImage,
        orientation: CGImagePropertyOrientation
    ) throws -> String {
        let handler = VNImageRequestHandler(cgImage: cgImage,
                                            orientation: orientation,
                                            options: [:])
        try handler.perform([request])
        let observations = request.results ?? []
        return observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }

    /// Maps an app locale to a Vision recognition language. Vision
    /// distinguishes Chinese by script; the other locales are used
    /// as-is, and an unsupported one falls back to automatic
    /// detection in `recognizeText`.
    private nonisolated static func visionLanguageCode(for localeID: String) -> String {
        switch localeID {
        case "zh-TW": return "zh-Hant"
        case "zh-CN": return "zh-Hans"
        default: return localeID
        }
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
