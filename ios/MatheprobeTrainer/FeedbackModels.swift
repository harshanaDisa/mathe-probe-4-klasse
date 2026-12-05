import Foundation
import ImageIO
import UniformTypeIdentifiers
import UIKit

enum FeedbackKind: String, CaseIterable, Identifiable {
    case bug
    case feature

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bug: return "Fehler melden"
        case .feature: return "Wunsch / Idee"
        }
    }

    var issuePrefix: String {
        switch self {
        case .bug: return "[Bug]"
        case .feature: return "[Feature]"
        }
    }
}

struct FeedbackDiagnostic: Equatable {
    let topic: String
    let taskNumber: Int
    let taskCount: Int
    let prompt: String
    let details: [String]
    let answers: [String]
    let expected: [String]
    let checkedResult: String?
}

struct FeedbackAttachment: Identifiable {
    let id: UUID
    let displayName: String
    let fileName: String
    let mediaType: String
    let data: Data
    let isScreenshot: Bool

    init(
        id: UUID = UUID(),
        displayName: String,
        fileName: String,
        mediaType: String,
        data: Data,
        isScreenshot: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.fileName = fileName
        self.mediaType = mediaType
        self.data = data
        self.isScreenshot = isScreenshot
    }

    static func image(
        data: Data,
        displayName: String,
        isScreenshot: Bool = false
    ) throws -> FeedbackAttachment {
        guard data.count <= FeedbackLimits.maximumFileBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2000
                ] as CFDictionary
              ),
              let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.8) else {
            throw FeedbackAttachmentError.invalidImage
        }
        guard jpeg.count <= FeedbackLimits.maximumFileBytes else {
            throw FeedbackAttachmentError.fileTooLarge(displayName)
        }

        let baseName = URL(fileURLWithPath: displayName)
            .deletingPathExtension()
            .lastPathComponent
        let jpgName = "\(baseName).jpg"
        return FeedbackAttachment(
            displayName: displayName,
            fileName: jpgName,
            mediaType: "image/jpeg",
            data: jpeg,
            isScreenshot: isScreenshot
        )
    }

    static func file(data: Data, name: String, mediaType: String) throws -> FeedbackAttachment {
        guard data.count <= FeedbackLimits.maximumFileBytes else {
            throw FeedbackAttachmentError.fileTooLarge(name)
        }
        if UTType(filenameExtension: URL(fileURLWithPath: name).pathExtension)?.conforms(to: .image) == true {
            return try image(data: data, displayName: name)
        }
        return FeedbackAttachment(
            displayName: name,
            fileName: name,
            mediaType: mediaType,
            data: data
        )
    }
}

enum FeedbackAttachmentError: LocalizedError {
    case invalidImage
    case fileTooLarge(String)

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            return "Bild konnte nicht gelesen werden."
        case .fileTooLarge(let name):
            return "\(name) ist größer als 15 MB."
        }
    }
}

enum FeedbackLimits {
    static let maximumAttachmentCount = 5
    static let maximumFileBytes = 15 * 1024 * 1024
    static let maximumTotalBytes = 30 * 1024 * 1024

    static func validate(_ attachments: [FeedbackAttachment]) throws {
        guard attachments.count <= maximumAttachmentCount else {
            throw FeedbackLimitError.tooManyAttachments
        }
        for attachment in attachments where attachment.data.count > maximumFileBytes {
            throw FeedbackAttachmentError.fileTooLarge(attachment.displayName)
        }
        let totalBytes = attachments.reduce(0) { $0 + $1.data.count }
        guard totalBytes <= maximumTotalBytes else {
            throw FeedbackLimitError.totalTooLarge
        }
    }
}

enum FeedbackLimitError: LocalizedError {
    case tooManyAttachments
    case totalTooLarge

    var errorDescription: String? {
        switch self {
        case .tooManyAttachments:
            return "Maximal 5 Anhänge pro Meldung."
        case .totalTooLarge:
            return "Anhänge dürfen zusammen höchstens 30 MB groß sein."
        }
    }
}

struct UploadedFeedbackAttachment {
    let displayName: String
    let mediaType: String
    let url: URL
}

enum FeedbackIssueBody {
    static func render(
        kind: FeedbackKind,
        description: String,
        diagnostic: FeedbackDiagnostic?,
        attachments: [UploadedFeedbackAttachment]
    ) -> String {
        var sections = [
            "## \(kind.title)",
            description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "_Keine zusätzliche Beschreibung._"
                : description.trimmingCharacters(in: .whitespacesAndNewlines)
        ]

        if kind == .bug, let diagnostic {
            sections.append("""
            ## Aufgaben-Kontext
            - **Thema:** `\(diagnostic.topic)`
            - **Aufgabe:** \(diagnostic.taskNumber) von \(diagnostic.taskCount)
            - **Prompt:** \(code(diagnostic.prompt))
            - **Details:** \(code(diagnostic.details.joined(separator: " | ")))
            - **Eingabe:** \(code(diagnostic.answers.joined(separator: ", ")))
            - **Erwartet:** \(code(diagnostic.expected.joined(separator: ", ")))
            - **Prüfung:** \(diagnostic.checkedResult ?? "Noch nicht geprüft")
            """)
        }

        if !attachments.isEmpty {
            let rows = attachments.map { attachment -> String in
                let name = markdownLabel(attachment.displayName)
                if attachment.mediaType.hasPrefix("image/") {
                    return "![\(name)](\(attachment.url.absoluteString))"
                }
                if attachment.mediaType.hasPrefix("audio/") {
                    return "- [🎙️ \(name) anhören](\(attachment.url.absoluteString))"
                }
                return "- [\(name)](\(attachment.url.absoluteString))"
            }
            sections.append("## Anhänge\n" + rows.joined(separator: "\n"))
        }

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unbekannt"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unbekannt"
        sections.append("""
        <details>
        <summary>App-Informationen</summary>

        - App: `\(version) (\(build))`
        - iOS: `\(UIDevice.current.systemVersion)`
        - Gerät: `\(UIDevice.current.model)`
        </details>
        """)
        return sections.joined(separator: "\n\n")
    }

    static func uploadName(for attachment: FeedbackAttachment, reportID: UUID) -> String {
        let originalName = URL(fileURLWithPath: attachment.fileName)
        let rawBase = originalName.deletingPathExtension().lastPathComponent
            .lowercased()
            .replacingOccurrences(of: "ä", with: "ae")
            .replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue")
            .replacingOccurrences(of: "ß", with: "ss")
        let source = rawBase
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        var slug = ""
        for scalar in source.unicodeScalars {
            let isASCIIAlphaNumeric = (48...57).contains(scalar.value)
                || (97...122).contains(scalar.value)
            if isASCIIAlphaNumeric {
                slug.append(Character(scalar))
            } else if !slug.isEmpty && !slug.hasSuffix("-") {
                slug.append("-")
            }
        }
        while slug.hasSuffix("-") {
            slug.removeLast()
        }
        if slug.isEmpty { slug = "file" }

        let extensionSource = originalName.pathExtension.lowercased()
        let safeExtension = extensionSource.unicodeScalars
            .filter { (48...57).contains($0.value) || (97...122).contains($0.value) }
            .map(String.init)
            .joined()
        let fileExtension = safeExtension.isEmpty ? "bin" : safeExtension
        return "feedback-\(reportID.uuidString.prefix(8).lowercased())-\(attachment.id.uuidString.prefix(8).lowercased())-\(slug).\(fileExtension)"
    }

    private static func code(_ value: String) -> String {
        "`\(value.replacingOccurrences(of: "`", with: "\\`").replacingOccurrences(of: "\n", with: " "))`"
    }

    private static func markdownLabel(_ value: String) -> String {
        value
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
            .replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)")
    }
}

enum FeedbackConfigurationStore {
    private static let repositoryKey = "github_feedback_repository"

    static var repository: String? {
        UserDefaults.standard.string(forKey: repositoryKey)
    }

    static func save(repository: String) {
        UserDefaults.standard.set(repository, forKey: repositoryKey)
    }
}
