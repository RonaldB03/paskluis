import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

enum SharedFileReader {
    private static let maxFiles = 12
    private static let maxPages = 48
    private static let imageEdge = 2400
    private static let maxBytes = 48 * 1024 * 1024
    private static let datePattern = #"\b(?:20\d{2}-\d{2}-\d{2}|\d{1,2}[-./]\d{1,2}[-./]20\d{2}|\d{1,2}\s+(?:jan(?:uari|uary)?|feb(?:ruari|ruary)?|maart|march|apr(?:il)?|mei|may|jun(?:i|e)?|jul(?:i|y)?|aug(?:ustus|ust)?|sep(?:t(?:ember)?)?|okt(?:ober)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?\s+20\d{2})\b"#
    private static let seatPattern = #"\b(?:stoel|seat|plaats)\s*[:#]?\s*[A-Z]?\d{1,4}[A-Z]?\b"#
    private static let genericLine = #"\b(?:tickets?|e-ticket|pdf|order|bestelling|bestelnummer|reservation|reservering|barcode|qr-code|stoel|seat|ingang)\b|^(?:concert|evenement|event)$"#

    private struct Result {
        var fileName = ""
        var name = ""
        var date = ""
        var codes: [SharedImportCode] = []
        var pages = 0
        var incomplete = false
    }

    static func read(_ items: [NSExtensionItem]) async -> SharedImportDraft {
        let providers = items.flatMap { $0.attachments ?? [] }.compactMap { provider in
            let types = provider.registeredTypeIdentifiers
            let type = types.first { UTType($0)?.conforms(to: .pdf) == true }
                ?? types.first { UTType($0)?.conforms(to: .image) == true }
            return type.map { (provider, $0) }
        }
        var result = Result()
        var seen = Set<String>()
        result.incomplete = providers.count > maxFiles
        for (provider, type) in providers.prefix(maxFiles) {
            if Task.isCancelled { break }
            if result.pages >= maxPages {
                result.incomplete = true
                break
            }
            let read = await read(provider, type: type, remaining: maxPages - result.pages)
            if result.fileName.isEmpty { result.fileName = read.fileName }
            if result.name.isEmpty { result.name = read.name }
            if result.date.isEmpty { result.date = read.date }
            result.pages += read.pages
            result.incomplete = result.incomplete || read.incomplete
            for code in read.codes where seen.insert(code.format + ":" + code.value).inserted {
                result.codes.append(code)
            }
        }
        let title = result.name.isEmpty
            ? (result.fileName as NSString).deletingPathExtension
            : result.name
        return SharedImportDraft(
            id: UUID().uuidString,
            fileName: result.fileName,
            name: title,
            date: result.date,
            codes: result.codes,
            approved: false,
            gift: false,
            incomplete: result.incomplete,
            readFailed: result.pages == 0
        )
    }

    private static func read(_ provider: NSItemProvider, type: String, remaining: Int) async -> Result {
        await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                // The provider deletes its temporary file after this callback.
                let result = autoreleasepool {
                    guard let url else { return Result(incomplete: true) }
                    var result = Result(fileName: String((provider.suggestedName ?? url.lastPathComponent).prefix(120)))
                    let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                    guard let size, size <= maxBytes else {
                        result.incomplete = true
                        return result
                    }
                    if UTType(type)?.conforms(to: .pdf) == true {
                        readPDF(url, remaining: remaining, result: &result)
                    } else if let image = thumbnail(url) {
                        scan(image, page: 0, text: "", result: &result)
                    } else {
                        result.incomplete = true
                    }
                    return result
                }
                continuation.resume(returning: result)
            }
        }
    }

    private static func readPDF(_ url: URL, remaining: Int, result: inout Result) {
        guard let document = PDFDocument(url: url), !document.isLocked else {
            result.incomplete = true
            return
        }
        let count = min(document.pageCount, remaining)
        if count < document.pageCount { result.incomplete = true }
        for index in 0..<count {
            autoreleasepool {
                guard let page = document.page(at: index),
                      let image = page.thumbnail(
                        of: CGSize(width: CGFloat(imageEdge), height: CGFloat(imageEdge)), for: .cropBox
                      ).cgImage else {
                    result.incomplete = true
                    return
                }
                scan(image, page: index + 1, text: page.string ?? "", result: &result)
            }
        }
    }

    private static func thumbnail(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: imageEdge,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func scan(_ image: CGImage, page: Int, text: String, result: inout Result) {
        let detection = VNDetectBarcodesRequest()
        let formats: [VNBarcodeSymbology] = [
            .qr, .ean8, .ean13, .upce, .code128, .code39, .code93, .codabar, .itf14, .i2of5,
        ]
        if let supported = try? detection.supportedSymbologies() {
            detection.symbologies = formats.filter(supported.contains)
        }
        let handler = VNImageRequestHandler(cgImage: image)
        do {
            try handler.perform([detection])
        } catch {
            result.incomplete = true
            return
        }
        result.pages += 1
        var content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if content.isEmpty {
            let ocr = VNRecognizeTextRequest()
            ocr.recognitionLevel = .fast
            if (try? ocr.supportedRecognitionLanguages().contains("nl-NL")) == true {
                ocr.recognitionLanguages = ["nl-NL", "en-US"]
            }
            try? handler.perform([ocr])
            content = (ocr.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }
        if result.date.isEmpty { result.date = match(datePattern, in: content) ?? "" }
        if result.name.isEmpty {
            result.name = content.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first {
                    (3...65).contains($0.count) && $0.contains(where: \.isLetter)
                        && match(datePattern, in: $0) == nil && match(genericLine, in: $0) == nil
                } ?? ""
        }
        let observations = (detection.results ?? []).sorted {
            let firstRow = ($0.boundingBox.midY * 50).rounded()
            let secondRow = ($1.boundingBox.midY * 50).rounded()
            if firstRow == secondRow {
                return $0.boundingBox.minX < $1.boundingBox.minX
            }
            return firstRow > secondRow
        }
        let seat = observations.count == 1 ? match(seatPattern, in: content) ?? "" : ""
        for observation in observations {
            guard let raw = observation.payloadStringValue,
                  !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let format = format(for: observation.symbology) else { continue }
            result.codes.append(SharedImportCode(value: raw, format: format, page: page, seat: seat))
        }
    }

    private static func match(_ pattern: String, in text: String) -> String? {
        guard let range = text.range(of: pattern, options: [.caseInsensitive, .regularExpression]) else {
            return nil
        }
        return String(text[range])
    }

    private static func format(for symbology: VNBarcodeSymbology) -> String? {
        switch symbology {
        case .qr: return "qr"
        case .ean8: return "ean8"
        case .ean13: return "ean13"
        case .upce: return "upce"
        case .code128: return "code128"
        case .code39: return "code39"
        case .code93: return "code93"
        case .codabar: return "codabar"
        case .itf14, .i2of5: return "itf"
        default: return nil
        }
    }
}
