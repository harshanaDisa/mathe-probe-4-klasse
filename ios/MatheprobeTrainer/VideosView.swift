import SwiftUI

/// Videos tab: explainer video cards, one per topic.
struct VideosView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(VideoCatalog.all) { video in
                        videoCard(video)
                    }
                }
                .padding(16)
            }
            .navigationTitle("Videos")
        }
    }

    private func videoCard(_ video: ExplainerVideo) -> some View {
        Button { model.showVideo(video) } label: {
            HStack(spacing: 12) {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(KidPalette.coral)
                VStack(alignment: .leading, spacing: 2) {
                    Text(video.title).font(.headline)
                    Text(video.desc)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(BouncyStyle())
    }
}