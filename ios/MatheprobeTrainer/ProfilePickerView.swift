import SwiftUI

/// Top-right navigation pill: avatar + name + chevron, tinted in the
/// child's favorite color. Opens the "Profil wechseln" sheet.
struct ProfilePill: View {
    @EnvironmentObject var model: AppModel
    @State private var showSheet = false

    var body: some View {
        Button {
            showSheet = true
        } label: {
            HStack(spacing: 4) {
                Text(model.activeProfile.avatar)
                Text(model.activeProfile.name)
                    .font(.subheadline.bold())
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.bold())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule().fill(FavoriteColor.color(model.activeProfile.favoriteColorId).opacity(0.18))
            )
            .overlay(
                Capsule().strokeBorder(FavoriteColor.color(model.activeProfile.favoriteColorId),
                                      lineWidth: KidThemeConfig.outlineWidth)
            )
            .foregroundStyle(.primary)
        }
        .buttonStyle(BouncyStyle())
        .sheet(isPresented: $showSheet) {
            ProfilePickerView(isLaunchPicker: false)
        }
    }
}

/// Netflix-Kids style profile switcher. Shown as a full-screen cold-launch
/// picker ("Wer übt heute?") or as a sheet from the profile pill.
struct ProfilePickerView: View {
    @EnvironmentObject var model: AppModel
    var isLaunchPicker: Bool = false

    @Environment(\.dismiss) private var dismiss
    /// Identifiable editor target: `profile == nil` means "create a new child".
    /// Using `.sheet(item:)` guarantees the sheet always has content
    /// (an `if let` inside `.sheet(isPresented:)` showed an empty sheet
    /// when adding a new profile).
    @State private var editorTarget: EditorTarget?

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 140), spacing: 14)]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(model.profiles) { profile in
                        profileCard(profile)
                    }
                    newProfileTile
                }
                .padding(16)
            }
            .navigationTitle(isLaunchPicker ? "Wer übt heute?" : "Profil wechseln")
            .navigationBarTitleDisplayMode(isLaunchPicker ? .large : .inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if !isLaunchPicker {
                        Button("Fertig") { dismiss() }
                    }
                }
                if !isLaunchPicker {
                    ToolbarItem(placement: .primaryAction) {
                        FeedbackAccessMenu()
                    }
                }
            }
        }
        .sheet(item: $editorTarget) { target in
            ProfileEditorView(profile: target.profile)
        }
    }

    /// Wraps the optional profile so SwiftUI can drive `.sheet(item:)`.
    private struct EditorTarget: Identifiable {
        let id = UUID()
        let profile: UserProfile?
    }

    private func profileCard(_ profile: UserProfile) -> some View {
        Button {
            model.switchProfile(profile)
            if !isLaunchPicker { dismiss() }
        } label: {
            VStack(spacing: 8) {
                Text(profile.avatar)
                    .font(.system(size: 52))
                Text(profile.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(profile.rankTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("⭐ \(profile.stars)")
                    .font(.subheadline.bold())
                    .foregroundStyle(KidPalette.gold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(FavoriteColor.color(profile.favoriteColorId).opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(FavoriteColor.color(profile.favoriteColorId), lineWidth: 2)
            )
        }
        .buttonStyle(BouncyStyle())
        .contextMenu {
            Button {
                editorTarget = EditorTarget(profile: profile)
            } label: {
                Label("Bearbeiten", systemImage: "pencil")
            }
        }
    }

    private var newProfileTile: some View {
        Button {
            editorTarget = EditorTarget(profile: nil)
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 44))
                Text("Neues Kind")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .foregroundStyle(.secondary)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .foregroundStyle(.secondary.opacity(0.5))
            )
        }
        .buttonStyle(BouncyStyle())
    }
}