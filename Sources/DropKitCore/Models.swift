import Foundation

public enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system
    case turkish
    case english

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System / Sistem"
        case .turkish: return "Türkçe"
        case .english: return "English"
        }
    }
}

public enum ShelfItemKind: String, Codable, Equatable {
    case image
    case pdf
    case document
    case video
    case audio
    case other

    public static func detect(url: URL) -> ShelfItemKind {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif":
            return .image
        case "pdf":
            return .pdf
        case "docx", "doc", "rtf", "rtfd", "odt", "txt", "md", "html", "htm":
            return .document
        case "mp4", "mov", "m4v":
            return .video
        case "mp3", "m4a", "wav", "aiff", "flac", "aac", "caf":
            return .audio
        default:
            return .other
        }
    }
}

public enum DocumentOutputFormat: String, Codable, CaseIterable, Identifiable {
    case docx
    case rtf
    case txt
    case html

    public var id: String { rawValue }
    public var fileExtension: String { rawValue }
    public var label: String { rawValue.uppercased() }
}

public struct ShelfItem: Identifiable, Equatable {
    public let id: UUID
    public let url: URL
    public let name: String
    public let fileSize: Int64
    public let kind: ShelfItemKind

    public init(id: UUID = UUID(), url: URL) {
        self.id = id
        self.url = url
        self.name = url.lastPathComponent
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        self.fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        self.kind = ShelfItemKind.detect(url: url)
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}

public enum ImageOutputFormat: String, Codable, CaseIterable, Identifiable {
    case jpg
    case png
    case heic
    case tiff

    public var id: String { rawValue }

    public var fileExtension: String { rawValue }

    public var label: String {
        rawValue.uppercased()
    }
}

public struct DropKitSettings: Codable, Equatable {
    public var language: AppLanguage
    public var jpegQuality: Double
    public var maxImageDimension: Int
    public var stripEXIF: Bool
    public var outputDirectory: String

    public init(
        language: AppLanguage = .system,
        jpegQuality: Double = 0.82,
        maxImageDimension: Int = 1920,
        stripEXIF: Bool = true,
        outputDirectory: String = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/DropKit").path
    ) {
        self.language = language
        self.jpegQuality = jpegQuality
        self.maxImageDimension = maxImageDimension
        self.stripEXIF = stripEXIF
        self.outputDirectory = outputDirectory
    }
}

public struct ConversionResult: Identifiable, Equatable {
    public let id: UUID
    public let outputURL: URL
    public let originalBytes: Int64
    public let outputBytes: Int64
    public let summary: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        outputURL: URL,
        originalBytes: Int64,
        outputBytes: Int64,
        summary: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.outputURL = outputURL
        self.originalBytes = originalBytes
        self.outputBytes = outputBytes
        self.summary = summary
        self.createdAt = createdAt
    }

    public var savedPercent: Int {
        guard originalBytes > 0 else { return 0 }
        let delta = Double(originalBytes - outputBytes) / Double(originalBytes) * 100.0
        return Int(delta.rounded())
    }
}
