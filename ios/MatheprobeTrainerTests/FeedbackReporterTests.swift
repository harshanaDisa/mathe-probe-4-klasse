import Foundation
import XCTest
@testable import MatheprobeTrainer

final class FeedbackReporterTests: XCTestCase {

    override func tearDown() {
        StubURLProtocol.handler = nil
        super.tearDown()
    }

    func testUploadNamesAreUniqueAndASCII() {
        let reportID = UUID()
        let first = FeedbackAttachment(
            displayName: "Übungsblatt 1 (final).PDF",
            fileName: "Übungsblatt 1 (final).PDF",
            mediaType: "application/pdf",
            data: Data([1])
        )
        let second = FeedbackAttachment(
            displayName: first.displayName,
            fileName: first.fileName,
            mediaType: first.mediaType,
            data: first.data
        )

        let firstName = FeedbackIssueBody.uploadName(for: first, reportID: reportID)
        let secondName = FeedbackIssueBody.uploadName(for: second, reportID: reportID)

        XCTAssertTrue(firstName.hasSuffix("-uebungsblatt-1-final.pdf"))
        XCTAssertNotEqual(firstName, secondName)
        XCTAssertTrue(firstName.unicodeScalars.allSatisfy(\.isASCII))
    }

    func testAttachmentLimitsRejectTooManyAndOversizedFiles() {
        let attachment = FeedbackAttachment(
            displayName: "Datei.pdf",
            fileName: "Datei.pdf",
            mediaType: "application/pdf",
            data: Data([1])
        )
        XCTAssertThrowsError(
            try FeedbackLimits.validate(Array(repeating: attachment, count: FeedbackLimits.maximumAttachmentCount + 1))
        )

        let oversized = FeedbackAttachment(
            displayName: "Zu groß.pdf",
            fileName: "Zu groß.pdf",
            mediaType: "application/pdf",
            data: Data(count: FeedbackLimits.maximumFileBytes + 1)
        )
        XCTAssertThrowsError(try FeedbackLimits.validate([oversized]))
    }

    func testBugIssueBodyIncludesTaskContextAndMediaLinks() {
        let diagnostic = FeedbackDiagnostic(
            topic: "rechenstrich",
            taskNumber: 3,
            taskCount: 10,
            prompt: "Ergänze bis zum nächsten vollen Tausender.",
            details: ["999 → +1 → ?"],
            answers: ["1000"],
            expected: ["1000"],
            checkedResult: "Falsch"
        )
        let screenshot = UploadedFeedbackAttachment(
            displayName: "Bildschirmfoto.jpg",
            mediaType: "image/jpeg",
            url: URL(string: "https://github.com/private/repo/releases/screenshot.jpg")!
        )
        let voice = UploadedFeedbackAttachment(
            displayName: "Sprachnotiz.m4a",
            mediaType: "audio/mp4",
            url: URL(string: "https://github.com/private/repo/releases/voice.m4a")!
        )

        let body = FeedbackIssueBody.render(
            kind: .bug,
            description: "Zwischenschritt wird falsch angezeigt.",
            diagnostic: diagnostic,
            attachments: [screenshot, voice]
        )

        XCTAssertTrue(body.contains("Aufgabe:** 3 von 10"))
        XCTAssertTrue(body.contains("Ergänze bis zum nächsten vollen Tausender."))
        XCTAssertTrue(body.contains("![Bildschirmfoto.jpg]"))
        XCTAssertTrue(body.contains("[🎙️ Sprachnotiz.m4a anhören]"))
        XCTAssertTrue(body.contains("Falsch"))
    }

    func testSubmitUploadsMediaAndCreatesIssueInPrivateRepository() async throws {
        var uploadedAssetCount = 0
        var createdIssueTitle: String?
        var createdIssueBody: String?
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            switch (request.httpMethod, path) {
            case ("GET", "/repos/private-owner/private-repo"):
                return (200, Data(#"{"private":true,"has_issues":true}"#.utf8))
            case ("GET", "/repos/private-owner/private-repo/releases/tags/feedback-attachments"):
                return (404, Data(#"{"message":"Not Found"}"#.utf8))
            case ("POST", "/repos/private-owner/private-repo/releases"):
                return (201, Data(#"{"id":42}"#.utf8))
            case ("POST", "/repos/private-owner/private-repo/releases/42/assets"):
                uploadedAssetCount += 1
                XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/pdf")
                return (201, Data(#"{"browser_download_url":"https://github.com/private-owner/private-repo/releases/download/feedback-attachments/file.pdf"}"#.utf8))
            case ("POST", "/repos/private-owner/private-repo/issues"):
                let bodyData = Self.readBody(from: request)
                let payload = try? JSONSerialization.jsonObject(with: bodyData) as? [String: String]
                createdIssueTitle = payload?["title"]
                createdIssueBody = payload?["body"]
                return (201, Data(#"{"html_url":"https://github.com/private-owner/private-repo/issues/12"}"#.utf8))
            default:
                XCTFail("Unexpected request: \(request.httpMethod ?? "?") \(path)")
                return (500, Data(#"{"message":"Unexpected request"}"#.utf8))
            }
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let reporter = GitHubFeedbackReporter(
            apiBaseURL: URL(string: "https://api.github.test")!,
            uploadsBaseURL: URL(string: "https://uploads.github.test")!,
            session: session
        )
        let attachment = FeedbackAttachment(
            displayName: "Lernzettel.pdf",
            fileName: "Lernzettel.pdf",
            mediaType: "application/pdf",
            data: Data([1, 2, 3])
        )

        let issueURL = try await reporter.submit(
            kind: .feature,
            title: "Neue Aufgaben",
            description: "Bitte ergänze Rechenaufgaben.",
            diagnostic: nil,
            attachments: [attachment],
            repositorySlug: "private-owner/private-repo",
            token: "test-token",
            progress: { _ in }
        )

        XCTAssertEqual(issueURL.absoluteString, "https://github.com/private-owner/private-repo/issues/12")
        XCTAssertEqual(uploadedAssetCount, 1)
        XCTAssertEqual(createdIssueTitle, "[Feature] Neue Aufgaben")
        XCTAssertTrue(createdIssueBody?.contains("Lernzettel.pdf") == true)
        XCTAssertTrue(createdIssueBody?.contains("Bitte ergänze Rechenaufgaben.") == true)
        session.invalidateAndCancel()
    }

    func testPublicRepositoryIsRejected() async {
        StubURLProtocol.handler = { _ in
            (200, Data(#"{"private":false,"has_issues":true}"#.utf8))
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let reporter = GitHubFeedbackReporter(
            apiBaseURL: URL(string: "https://api.github.test")!,
            uploadsBaseURL: URL(string: "https://uploads.github.test")!,
            session: URLSession(configuration: configuration)
        )

        do {
            try await reporter.verifyRepository("public-owner/public-repo", token: "test-token")
            XCTFail("Public repository must be rejected.")
        } catch FeedbackReporterError.publicRepository {
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTextOnlyIssueDoesNotCreateRelease() async throws {
        var createdIssue = false
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET", path == "/repos/private-owner/private-repo" {
                return (200, Data(#"{"private":true,"has_issues":true}"#.utf8))
            }
            if request.httpMethod == "POST", path == "/repos/private-owner/private-repo/issues" {
                createdIssue = true
                return (201, Data(#"{"html_url":"https://github.com/private-owner/private-repo/issues/13"}"#.utf8))
            }
            XCTFail("Text-only issue made unexpected request: \(request.httpMethod ?? "?") \(path)")
            return (500, Data(#"{"message":"Unexpected request"}"#.utf8))
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let reporter = GitHubFeedbackReporter(
            apiBaseURL: URL(string: "https://api.github.test")!,
            uploadsBaseURL: URL(string: "https://uploads.github.test")!,
            session: URLSession(configuration: configuration)
        )

        _ = try await reporter.submit(
            kind: .bug,
            title: "Text-only bug",
            description: "No attachment.",
            diagnostic: nil,
            attachments: [],
            repositorySlug: "private-owner/private-repo",
            token: "test-token",
            progress: { _ in }
        )
        XCTAssertTrue(createdIssue)
    }

    private static func readBody(from request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return Data()
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let (status, data) = handler(request)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
