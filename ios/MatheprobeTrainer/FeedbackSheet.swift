import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct FeedbackSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var voiceRecorder = VoiceNoteRecorder()

    let diagnostic: FeedbackDiagnostic?
    let screenshotData: Data?
    let screenshotCaptureFailed: Bool
    private let initialKind: FeedbackKind

    @State private var kind: FeedbackKind
    @State private var title = ""
    @State private var description = ""
    @State private var attachments: [FeedbackAttachment] = []
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var showFileImporter = false
    @State private var showSettings = false
    @State private var configuredRepository = FeedbackConfigurationStore.repository
    @State private var isSending = false
    @State private var progressText = ""
    @State private var errorMessage: String?
    @State private var issueURL: URL?
    @State private var attachmentError: String?
    @State private var screenshotAdded = false

    init(
        initialKind: FeedbackKind,
        diagnostic: FeedbackDiagnostic? = nil,
        screenshotData: Data? = nil,
        screenshotCaptureFailed: Bool = false
    ) {
        self.initialKind = initialKind
        self.diagnostic = diagnostic
        self.screenshotData = screenshotData
        self.screenshotCaptureFailed = screenshotCaptureFailed
        _kind = State(initialValue: initialKind)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Meldung") {
                    Picker("Art", selection: $kind) {
                        Text("Fehler").tag(FeedbackKind.bug)
                        Text("Wunsch").tag(FeedbackKind.feature)
                    }
                    .pickerStyle(.segmented)

                    TextField("Kurzer Titel", text: $title)
                        .textInputAutocapitalization(.sentences)

                    TextEditor(text: $description)
                        .frame(minHeight: 100)
                        .overlay(alignment: .topLeading) {
                            if description.isEmpty {
                                Text(kind == .bug
                                     ? "Was ist passiert? Was hast du erwartet?"
                                     : "Welche Aufgabe oder Verbesserung wünschst du dir?")
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                }

                Section("Dateien und Fotos") {
                    PhotosPicker(
                        selection: $selectedPhotos,
                        maxSelectionCount: FeedbackLimits.maximumAttachmentCount,
                        matching: .images
                    ) {
                        Label("Fotos auswählen", systemImage: "photo")
                    }
                    .disabled(isSending)
                    .onChange(of: selectedPhotos) { items in
                        Swift.Task { await addPhotos(items) }
                    }

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Dateien auswählen", systemImage: "doc")
                    }
                    .disabled(isSending)

                    if let attachmentError {
                        Text(attachmentError)
                            .font(.caption)
                            .foregroundStyle(KidPalette.coral)
                    }

                    ForEach(attachments) { attachment in
                        attachmentRow(attachment)
                    }
                }

                Section("Sprachnotiz") {
                    HStack(spacing: 12) {
                        Button {
                            if voiceRecorder.isRecording {
                                voiceRecorder.stopRecording()
                            } else {
                                voiceRecorder.startRecording()
                            }
                        } label: {
                            Label(
                                voiceRecorder.isRecording ? "Aufnahme stoppen" : "Aufnehmen",
                                systemImage: voiceRecorder.isRecording ? "stop.circle.fill" : "mic.circle.fill"
                            )
                        }
                        .disabled(isSending)

                        if voiceRecorder.isRecording {
                            Text("\(voiceRecorder.durationText) / 1:00")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    if voiceRecorder.recordedURL != nil {
                        HStack {
                            Label("Sprachnotiz bereit", systemImage: "waveform")
                            Spacer()
                            Button {
                                voiceRecorder.togglePlayback()
                            } label: {
                                Image(systemName: voiceRecorder.isPlaying ? "stop.fill" : "play.fill")
                            }
                            .accessibilityLabel(voiceRecorder.isPlaying ? "Wiedergabe stoppen" : "Sprachnotiz abspielen")

                            Button(role: .destructive) {
                                voiceRecorder.deleteRecording()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .accessibilityLabel("Sprachnotiz löschen")
                        }
                    }

                    if let message = voiceRecorder.errorMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(KidPalette.coral)
                    }
                }

                if let diagnostic, kind == .bug {
                    Section("Automatischer Aufgaben-Kontext") {
                        Text("\(diagnostic.topic) · Aufgabe \(diagnostic.taskNumber) von \(diagnostic.taskCount)")
                        Text(diagnostic.prompt)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Privater Upload") {
                    if let configuredRepository {
                        Label(configuredRepository, systemImage: "lock.shield")
                            .font(.caption)
                    } else {
                        Text("GitHub-Repo ist noch nicht eingerichtet.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button("GitHub einrichten") {
                        showSettings = true
                    }
                    .disabled(isSending)
                }

                if !progressText.isEmpty {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(progressText)
                                .font(.caption)
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(KidPalette.coral)
                    }
                }

                if let issueURL {
                    Section("Meldung erstellt") {
                        Link(destination: issueURL) {
                            Label("GitHub-Issue öffnen", systemImage: "arrow.up.right.square")
                        }
                        Button("Fertig") { dismiss() }
                    }
                }
            }
            .navigationTitle(kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                        .disabled(isSending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        submit()
                    } label: {
                        if isSending {
                            ProgressView()
                        } else {
                            Text("Senden")
                        }
                    }
                    .disabled(isSending || issueURL != nil || !hasContent)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.image, .pdf, .plainText, .json],
                allowsMultipleSelection: true,
                onCompletion: importFiles
            )
            .sheet(isPresented: $showSettings) {
                FeedbackSettingsView()
                    .onDisappear {
                        configuredRepository = FeedbackConfigurationStore.repository
                    }
            }
            .onAppear(perform: addInitialScreenshot)
            .onDisappear(perform: voiceRecorder.cleanup)
        }
        .interactiveDismissDisabled(isSending)
    }

    private var hasContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !attachments.isEmpty
            || voiceRecorder.recordedURL != nil
    }

    private func addInitialScreenshot() {
        guard !screenshotAdded else { return }
        screenshotAdded = true
        if let screenshotData {
            do {
                let screenshot = try FeedbackAttachment.image(
                    data: screenshotData,
                    displayName: "Bildschirmfoto.jpg",
                    isScreenshot: true
                )
                try addAttachment(screenshot)
            } catch {
                attachmentError = error.localizedDescription
            }
        } else if screenshotCaptureFailed {
            attachmentError = "Bildschirmfoto konnte nicht aufgenommen werden."
        }
    }

    @ViewBuilder
    private func attachmentRow(_ attachment: FeedbackAttachment) -> some View {
        HStack(spacing: 10) {
            if attachment.mediaType.hasPrefix("image/"),
               let image = UIImage(data: attachment.data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 42, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            } else {
                Image(systemName: attachment.isScreenshot ? "rectangle.dashed" : "doc.text")
                    .font(.title3)
                    .frame(width: 42, height: 42)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.isScreenshot ? "Bildschirmfoto" : attachment.displayName)
                    .font(.caption)
                    .lineLimit(1)
                Text(ByteCountFormatter.string(fromByteCount: Int64(attachment.data.count), countStyle: .file))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) {
                attachments.removeAll { $0.id == attachment.id }
                attachmentError = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .accessibilityLabel("Anhang entfernen")
        }
    }

    @MainActor
    private func addPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        for item in items {
            guard attachments.count < FeedbackLimits.maximumAttachmentCount else {
                attachmentError = FeedbackLimitError.tooManyAttachments.localizedDescription
                break
            }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw FeedbackAttachmentError.invalidImage
                }
                let attachment = try FeedbackAttachment.image(
                    data: data,
                    displayName: "Foto \(attachments.count + 1).jpg"
                )
                try addAttachment(attachment)
            } catch {
                attachmentError = error.localizedDescription
            }
        }
        selectedPhotos = []
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            for url in urls {
                guard attachments.count < FeedbackLimits.maximumAttachmentCount else {
                    throw FeedbackLimitError.tooManyAttachments
                }
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if hasAccess { url.stopAccessingSecurityScopedResource() }
                }
                let fileSize = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard fileSize <= FeedbackLimits.maximumFileBytes else {
                    throw FeedbackAttachmentError.fileTooLarge(url.lastPathComponent)
                }
                let data = try Data(contentsOf: url)
                let mediaType = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType
                    ?? "application/octet-stream"
                let attachment = try FeedbackAttachment.file(
                    data: data,
                    name: url.lastPathComponent,
                    mediaType: mediaType
                )
                try addAttachment(attachment)
            }
        } catch {
            attachmentError = error.localizedDescription
        }
    }

    private func addAttachment(_ attachment: FeedbackAttachment) throws {
        var updated = attachments
        updated.append(attachment)
        try FeedbackLimits.validate(updated + (try recordedVoiceAttachmentIfAvailable()))
        attachments = updated
        attachmentError = nil
    }

    private func recordedVoiceAttachmentIfAvailable() throws -> [FeedbackAttachment] {
        guard let data = try voiceRecorder.audioData() else { return [] }
        return [FeedbackAttachment(
            displayName: "Sprachnotiz.m4a",
            fileName: "Sprachnotiz.m4a",
            mediaType: "audio/mp4",
            data: data
        )]
    }

    private func submit() {
        errorMessage = nil
        let repository = FeedbackConfigurationStore.repository ?? ""
        guard !repository.isEmpty else {
            errorMessage = "Richte zuerst ein privates GitHub-Repo ein."
            return
        }

        do {
            var reportAttachments = attachments
            if let voiceData = try voiceRecorder.audioData() {
                reportAttachments.append(FeedbackAttachment(
                    displayName: "Sprachnotiz.m4a",
                    fileName: "Sprachnotiz.m4a",
                    mediaType: "audio/mp4",
                    data: voiceData
                ))
            }
            try FeedbackLimits.validate(reportAttachments)
            guard let token = try FeedbackTokenStore.load(), !token.isEmpty else {
                errorMessage = "GitHub-Token fehlt. Richte das private Repo erneut ein."
                return
            }

            isSending = true
            progressText = "Privates Repo prüfen …"
            let resolvedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (voiceRecorder.recordedURL == nil ? kind.title : "\(kind.title) mit Sprachnotiz")
                : title
            Swift.Task {
                do {
                    let url = try await GitHubFeedbackReporter().submit(
                        kind: kind,
                        title: resolvedTitle,
                        description: description,
                        diagnostic: diagnostic,
                        attachments: reportAttachments,
                        repositorySlug: repository,
                        token: token,
                        progress: { progressText = $0 }
                    )
                    issueURL = url
                    progressText = "Fertig."
                    isSending = false
                } catch {
                    errorMessage = "\(error.localizedDescription) Deine Anhänge sind noch offen und können erneut gesendet werden."
                    progressText = ""
                    isSending = false
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct FeedbackSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isUnlocked = false
    @State private var showParentGate = true
    @State private var repository = FeedbackConfigurationStore.repository ?? ""
    @State private var token = ""
    @State private var isChecking = false
    @State private var statusMessage: String?
    @State private var statusIsError = false

    var body: some View {
        NavigationStack {
            Group {
                if isUnlocked {
                    Form {
                        Section("Privates GitHub-Repo") {
                            TextField("owner/repo", text: $repository)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                            SecureField("Fine-grained GitHub-Token", text: $token)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Text("Token braucht Issues: write und Contents: write. Token bleibt im iOS-Schlüsselbund.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("Uploads werden abgelehnt, wenn Repo öffentlich ist.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if let statusMessage {
                            Section {
                                Text(statusMessage)
                                    .font(.caption)
                                    .foregroundStyle(statusIsError ? KidPalette.coral : KidPalette.mint)
                            }
                        }

                        Section {
                            Button {
                                connect()
                            } label: {
                                if isChecking {
                                    ProgressView()
                                        .frame(maxWidth: .infinity)
                                } else {
                                    Label("Prüfen und speichern", systemImage: "lock.shield")
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .disabled(isChecking || repository.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                } else {
                    ProgressView("Elternfreigabe erforderlich")
                }
            }
            .navigationTitle("GitHub einrichten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                }
            }
            .sheet(isPresented: $showParentGate) {
                ParentGateView(action: "GitHub-Feedback einrichten", onPassed: {
                    showParentGate = false
                    isUnlocked = true
                })
            }
        }
    }

    private func connect() {
        let cleanRepository = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        let enteredToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        isChecking = true
        statusMessage = nil
        Swift.Task {
            do {
                let savedToken = try FeedbackTokenStore.load()
                let activeToken = enteredToken.isEmpty ? savedToken : enteredToken
                guard let activeToken, !activeToken.isEmpty else {
                    throw FeedbackSettingsError.tokenMissing
                }
                try await GitHubFeedbackReporter().verifyRepository(cleanRepository, token: activeToken)
                if !enteredToken.isEmpty { try FeedbackTokenStore.save(enteredToken) }
                FeedbackConfigurationStore.save(repository: cleanRepository)
                repository = cleanRepository
                token = ""
                statusMessage = "Privates Repo verbunden und gespeichert."
                statusIsError = false
            } catch {
                statusMessage = error.localizedDescription
                statusIsError = true
            }
            isChecking = false
        }
    }
}

private enum FeedbackSettingsError: LocalizedError {
    case tokenMissing

    var errorDescription: String? {
        "Gib ein Fine-grained GitHub-Token ein."
    }
}
