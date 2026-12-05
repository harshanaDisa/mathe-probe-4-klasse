import Foundation
import Security

enum FeedbackTokenStore {
    private static let service = "com.chanuk.mathe.feedback"
    private static let account = "github-token"

    static func load() throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let token = String(data: data, encoding: .utf8) else {
            throw FeedbackReporterError.keychain(status)
        }
        return token
    }

    static func save(_ token: String) throws {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let updates: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, updates as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw FeedbackReporterError.keychain(addStatus)
            }
        } else if status != errSecSuccess {
            throw FeedbackReporterError.keychain(status)
        }
    }
}

struct GitHubFeedbackReporter {
    private let apiBaseURL: URL
    private let uploadsBaseURL: URL
    private let session: URLSession

    init(
        apiBaseURL: URL = URL(string: "https://api.github.com")!,
        uploadsBaseURL: URL = URL(string: "https://uploads.github.com")!,
        session: URLSession = .shared
    ) {
        self.apiBaseURL = apiBaseURL
        self.uploadsBaseURL = uploadsBaseURL
        self.session = session
    }

    func verifyRepository(_ slug: String, token: String) async throws {
        let repository = try GitHubRepository(slug: slug)
        let url = repositoryURL(repository, baseURL: apiBaseURL)
        let (data, _) = try await send(url, method: "GET", token: token)
        let details = try JSONDecoder().decode(RepositoryResponse.self, from: data)
        guard details.isPrivate else { throw FeedbackReporterError.publicRepository }
        guard details.hasIssues else { throw FeedbackReporterError.issuesDisabled }
    }

    func submit(
        kind: FeedbackKind,
        title: String,
        description: String,
        diagnostic: FeedbackDiagnostic?,
        attachments: [FeedbackAttachment],
        repositorySlug: String,
        token: String,
        progress: @MainActor (String) -> Void
    ) async throws -> URL {
        let repository = try GitHubRepository(slug: repositorySlug)
        try await verifyRepository(repository.slug, token: token)

        let reportID = UUID()
        var uploaded: [UploadedFeedbackAttachment] = []
        if !attachments.isEmpty {
            let release = try await findOrCreateRelease(repository, token: token)
            for (index, attachment) in attachments.enumerated() {
                await progress("Datei \(index + 1) von \(attachments.count) hochladen …")
                let fileName = FeedbackIssueBody.uploadName(for: attachment, reportID: reportID)
                let url = try uploadURL(repository, releaseID: release.id, fileName: fileName)
                var request = URLRequest(url: url)
                request.httpMethod = "POST"
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.setValue(attachment.mediaType, forHTTPHeaderField: "Content-Type")
                request.httpBody = attachment.data
                let (data, _) = try await perform(request)
                let asset = try JSONDecoder().decode(UploadedAssetResponse.self, from: data)
                guard let assetURL = URL(string: asset.browserDownloadURL) else {
                    throw FeedbackReporterError.invalidResponse
                }
                uploaded.append(UploadedFeedbackAttachment(
                    displayName: attachment.displayName,
                    mediaType: attachment.mediaType,
                    url: assetURL
                ))
            }
        }

        await progress("GitHub-Issue erstellen …")
        let issueTitle = makeIssueTitle(kind: kind, title: title)
        let issueBody = FeedbackIssueBody.render(
            kind: kind,
            description: description,
            diagnostic: diagnostic,
            attachments: uploaded
        )
        let issueURL = repositoryURL(repository, baseURL: apiBaseURL)
            .appendingPathComponent("issues")
        let payload = CreateIssueRequest(title: issueTitle, body: issueBody)
        var request = URLRequest(url: issueURL)
        request.httpMethod = "POST"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)
        let (data, _) = try await perform(request)
        let issue = try JSONDecoder().decode(IssueResponse.self, from: data)
        guard let url = URL(string: issue.htmlURL) else {
            throw FeedbackReporterError.invalidResponse
        }
        return url
    }

    private func findOrCreateRelease(
        _ repository: GitHubRepository,
        token: String
    ) async throws -> ReleaseResponse {
        let releaseURL = repositoryURL(repository, baseURL: apiBaseURL)
            .appendingPathComponent("releases")
            .appendingPathComponent("tags")
            .appendingPathComponent("feedback-attachments")
        do {
            let (data, _) = try await send(releaseURL, method: "GET", token: token)
            return try JSONDecoder().decode(ReleaseResponse.self, from: data)
        } catch let error as FeedbackReporterError where error.statusCode == 404 {
            let createURL = repositoryURL(repository, baseURL: apiBaseURL)
                .appendingPathComponent("releases")
            var request = URLRequest(url: createURL)
            request.httpMethod = "POST"
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(CreateReleaseRequest(
                tagName: "feedback-attachments",
                name: "Private feedback attachments",
                body: "Private media uploaded by the Matheprobe app."
            ))
            let (data, _) = try await perform(request)
            return try JSONDecoder().decode(ReleaseResponse.self, from: data)
        }
    }

    private func uploadURL(
        _ repository: GitHubRepository,
        releaseID: Int,
        fileName: String
    ) throws -> URL {
        let base = uploadsBaseURL
            .appendingPathComponent("repos")
            .appendingPathComponent(repository.owner)
            .appendingPathComponent(repository.name)
            .appendingPathComponent("releases")
            .appendingPathComponent(String(releaseID))
            .appendingPathComponent("assets")
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw FeedbackReporterError.invalidResponse
        }
        components.queryItems = [URLQueryItem(name: "name", value: fileName)]
        guard let url = components.url else { throw FeedbackReporterError.invalidResponse }
        return url
    }

    private func repositoryURL(_ repository: GitHubRepository, baseURL: URL) -> URL {
        baseURL
            .appendingPathComponent("repos")
            .appendingPathComponent(repository.owner)
            .appendingPathComponent(repository.name)
    }

    private func send(_ url: URL, method: String, token: String) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await perform(request)
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var request = request
        request.timeoutInterval = 120
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw FeedbackReporterError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let decoded = try? JSONDecoder().decode(GitHubErrorResponse.self, from: data)
            let message = decoded?.message ?? "Bitte Token und Repo-Berechtigungen prüfen."
            throw FeedbackReporterError.httpStatus(httpResponse.statusCode, message)
        }
        return (data, httpResponse)
    }

    private func makeIssueTitle(kind: FeedbackKind, title: String) -> String {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = cleanTitle.isEmpty ? kind.title : cleanTitle
        return String("\(kind.issuePrefix) \(value)".prefix(240))
    }
}

private struct GitHubRepository {
    let owner: String
    let name: String

    var slug: String { "\(owner)/\(name)" }

    init(slug: String) throws {
        let parts = slug.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard parts.count == 2,
              parts.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) }) else {
            throw FeedbackReporterError.invalidRepository
        }
        owner = String(parts[0])
        name = String(parts[1])
    }
}

private struct RepositoryResponse: Decodable {
    let isPrivate: Bool
    let hasIssues: Bool

    enum CodingKeys: String, CodingKey {
        case isPrivate = "private"
        case hasIssues = "has_issues"
    }
}

private struct ReleaseResponse: Decodable {
    let id: Int
}

private struct UploadedAssetResponse: Decodable {
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case browserDownloadURL = "browser_download_url"
    }
}

private struct IssueResponse: Decodable {
    let htmlURL: String

    enum CodingKeys: String, CodingKey {
        case htmlURL = "html_url"
    }
}

private struct GitHubErrorResponse: Decodable {
    let message: String
}

private struct CreateIssueRequest: Encodable {
    let title: String
    let body: String
}

private struct CreateReleaseRequest: Encodable {
    let tagName: String
    let name: String
    let body: String

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
    }
}

enum FeedbackReporterError: LocalizedError {
    case invalidRepository
    case publicRepository
    case issuesDisabled
    case invalidResponse
    case keychain(OSStatus)
    case httpStatus(Int, String)

    var statusCode: Int? {
        if case .httpStatus(let status, _) = self { return status }
        return nil
    }

    var errorDescription: String? {
        switch self {
        case .invalidRepository:
            return "Repo muss im Format owner/repo stehen."
        case .publicRepository:
            return "Repo ist öffentlich. Medien werden nur in privaten Repos hochgeladen."
        case .issuesDisabled:
            return "GitHub Issues sind für dieses Repo deaktiviert."
        case .invalidResponse:
            return "GitHub hat eine ungültige Antwort geliefert."
        case .keychain(let status):
            return "GitHub-Token konnte im Schlüsselbund nicht verarbeitet werden (Fehler \(status))."
        case .httpStatus(let status, let message):
            return "GitHub-Anfrage fehlgeschlagen (HTTP \(status)): \(message)"
        }
    }
}
