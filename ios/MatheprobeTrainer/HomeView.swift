import SwiftUI

/// Home tab: exam countdown, quick-start, gentle tips.
struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    greeting
                    countdownCard
                    quickStartCard
                    tipCard
                }
                .padding(16)
            }
            .navigationTitle("Matheprobe Trainer")
        }
    }

    private var greeting: some View {
        VStack(spacing: 6) {
            Text("👋 Hi!")
                .font(.largeTitle.bold())
            Text("Bereit für die Matheprobe?")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var countdownCard: some View {
        let days = KidPalette.daysUntilExam
        return VStack(spacing: 4) {
            if days > 0 {
                Text("\(days)")
                    .font(.system(size: 56, weight: .heavy, design: .rounded))
                    .foregroundStyle(KidPalette.coral)
                Text(days == 1 ? "Tag bis zur Matheprobe" : "Tage bis zur Matheprobe")
                    .font(.headline)
            } else if days == 0 {
                Text("🍀")
                    .font(.system(size: 56))
                Text("Heute ist die Matheprobe — du schaffst das!")
                    .font(.headline)
                    .multilineTextAlignment(.center)
            } else {
                Text("🎉")
                    .font(.system(size: 56))
                Text("Die Matheprobe ist vorbei. Super gemacht!")
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(KidPalette.coralSoft)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var quickStartCard: some View {
        let topic = model.weakestTopic()
        return VStack(alignment: .leading, spacing: 12) {
            Label("Schnellstart", systemImage: "bolt.fill")
                .font(.headline)
                .foregroundStyle(KidPalette.sunny)
            Text("Übe am besten: \(topic.emoji) \(topic.title)")
                .font(.title3.bold())
            Text(topic.desc)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button {
                model.sessionLength = 10
                model.startTopic(topic)
            } label: {
                Label("Jetzt üben!", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(KidPrimaryButtonStyle(tint: KidPalette.color(for: topic)))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KidPalette.sunnySoft)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var tipCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Tipp der Woche", systemImage: "lightbulb.fill")
                .font(.headline)
                .foregroundStyle(KidPalette.grape)
            Text("Jeden Tag ein bisschen üben ist besser als einmal am Ende alles. Du schaffst das! 💪")
                .font(.subheadline)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KidPalette.grapeSoft)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}