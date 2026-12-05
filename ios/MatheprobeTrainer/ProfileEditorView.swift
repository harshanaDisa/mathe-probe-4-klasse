import SwiftUI

/// Create or edit a child profile: name, avatar, favorite color, exam date,
/// daily goal, sound/haptics, and high-contrast toggles.
struct ProfileEditorView: View {
    @EnvironmentObject var model: AppModel
    /// nil → creating a new profile.
    let profile: UserProfile?

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var avatar: String
    @State private var favoriteColorId: String
    @State private var hasExamDate: Bool
    @State private var examDate: Date
    @State private var dailyGoal: Int
    @State private var soundEnabled: Bool
    @State private var hapticsEnabled: Bool
    @State private var highContrast: Bool
    @State private var showParentGate = false
    @State private var nameError = false

    private let goalOptions = [5, 10, 15, 20]

    init(profile: UserProfile?) {
        self.profile = profile
        _name = State(initialValue: profile?.name ?? "")
        _avatar = State(initialValue: profile?.avatar ?? AvatarChoices.all.first!)
        _favoriteColorId = State(initialValue: profile?.favoriteColorId ?? "cobalt")
        // New children default to the family exam date (matches UserProfile.init);
        // editing keeps whatever the profile already has.
        _hasExamDate = State(initialValue: profile == nil || profile?.examDate != nil)
        _examDate = State(initialValue: profile?.examDate ?? KidPalette.examDate)
        _dailyGoal = State(initialValue: profile?.dailyGoalTasks ?? 10)
        _soundEnabled = State(initialValue: profile?.soundEnabled ?? true)
        _hapticsEnabled = State(initialValue: profile?.hapticsEnabled ?? true)
        _highContrast = State(initialValue: profile?.highContrast ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name des Kindes", text: $name)
                        .font(.title3)
                    if nameError {
                        Text("Bitte einen Namen eingeben.")
                            .font(.caption)
                            .foregroundStyle(KidPalette.coral)
                    }
                }

                Section("Avatar") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 10)], spacing: 10) {
                        ForEach(AvatarChoices.all, id: \.self) { icon in
                            Button {
                                avatar = icon
                            } label: {
                                Text(icon)
                                    .font(.system(size: 34))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(avatar == icon
                                                  ? FavoriteColor.color(favoriteColorId).opacity(0.25)
                                                  : Color(.secondarySystemGroupedBackground))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(avatar == icon ? FavoriteColor.color(favoriteColorId) : .clear,
                                                          lineWidth: 2)
                                    )
                            }
                            .buttonStyle(BouncyStyle())
                        }
                    }
                }

                Section("Lieblingsfarbe") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 10)], spacing: 12) {
                        ForEach(FavoriteColor.all, id: \.id) { option in
                            Button {
                                favoriteColorId = option.id
                            } label: {
                                VStack(spacing: 4) {
                                    Circle()
                                        .fill(option.color)
                                        .frame(width: 40, height: 40)
                                        .overlay(
                                            Circle().strokeBorder(.white, lineWidth: 2)
                                        )
                                        .overlay(
                                            favoriteColorId == option.id
                                            ? Image(systemName: "checkmark").foregroundStyle(.white).bold()
                                            : nil
                                        )
                                    Text(option.name)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(BouncyStyle())
                        }
                    }
                }

                Section("Matheprobe") {
                    Toggle("Matheprobe-Datum setzen", isOn: $hasExamDate)
                    if hasExamDate {
                        DatePicker("Prüfungsdatum", selection: $examDate)
                            .datePickerStyle(.compact)
                    }
                }

                Section("Tagesziel") {
                    Picker("Aufgaben pro Tag", selection: $dailyGoal) {
                        ForEach(goalOptions, id: \.self) { n in
                            Text("\(n) Aufgaben").tag(n)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Barrierefreiheit & Sound") {
                    Toggle("Sound", isOn: $soundEnabled)
                    Toggle("Haptik (Vibration)", isOn: $hapticsEnabled)
                    Toggle("Hoher Kontrast", isOn: $highContrast)
                }

                if profile != nil {
                    Section {
                        Button("Kind löschen", role: .destructive) {
                            showParentGate = true
                        }
                    }
                }
            }
            .navigationTitle(profile == nil ? "Neues Kind" : "Profil bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $showParentGate) {
                ParentGateView(action: "Profil löschen", onPassed: {
                    showParentGate = false
                    if let profile = profile {
                        model.deleteProfile(profile.id)
                    }
                    dismiss()
                })
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            nameError = true
            return
        }
        var p = profile ?? UserProfile(name: trimmed)
        p.name = trimmed
        p.avatar = avatar
        p.favoriteColorId = favoriteColorId
        p.examDate = hasExamDate ? examDate : nil
        p.dailyGoalTasks = dailyGoal
        p.soundEnabled = soundEnabled
        p.hapticsEnabled = hapticsEnabled
        p.highContrast = highContrast
        if profile == nil {
            model.addProfile(p)
        } else {
            model.updateProfile(p)
        }
        dismiss()
    }
}