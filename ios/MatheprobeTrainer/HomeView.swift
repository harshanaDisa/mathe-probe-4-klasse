import SwiftUI

/// Home tab: personalized greeting, exam countdown, daily goal, quick-start.
struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @Binding var tab: AppTab

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    greeting
                    if model.activeProfile.examDate != nil {
                        countdownCard
                    }
                    dailyGoalCard
                    quickStartCard
                    tipCard
                }
                .padding(16)
            }
            .navigationTitle("Matheprobe Trainer")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    ProfilePill()
                }
            }
        }
    }

    private var greeting: some View {
        VStack(spacing: 6) {
            Text("\(model.activeProfile.avatar) Hallo, \(model.activeProfile.name)!")
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            Text(model.activeProfile.rankTitle)
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var countdownCard: some View {
        let date = model.activeProfile.examDate ?? KidPalette.examDate
        let days = KidPalette.daysUntil(date)
        return VStack(spacing: 4) {
            if days > 0 {
                Text("\(days)")
                    .font(.system(size: 56, weight: .heavy, design: .rounded))
                    .monospacedDigit()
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
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(KidPalette.coral, lineWidth: KidThemeConfig.outlineWidth)
        )
    }

    private var dailyGoalCard: some View {
        let goal = model.activeProfile.dailyGoalTasks
        let done = model.activeProfile.tasksToday
        let pct = goal > 0 ? min(1, Double(done) / Double(goal)) : 0
        return HStack(spacing: 16) {
            ZStack {
                Circle()
                    .strokeBorder(KidPalette.mintSoft, lineWidth: 8)
                    .frame(width: 64, height: 64)
                Circle()
                    .trim(from: 0, to: pct)
                    .stroke(KidPalette.mint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .frame(width: 64, height: 64)
                    .rotationEffect(.degrees(-90))
                Text("\(done)/\(goal)")
                    .font(.caption.bold())
                    .monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Heute: \(done) / \(goal) Aufgaben")
                    .font(.headline)
                if done >= goal && goal > 0 {
                    Text("Tagesziel erreicht — stark! 🎉")
                        .font(.subheadline)
                        .foregroundStyle(KidPalette.mint)
                } else {
                    Text("🔥 \(model.activeProfile.dailyStreak) Tage Serie")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(KidPalette.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(KidPalette.mint.opacity(0.5), lineWidth: KidThemeConfig.outlineWidth)
        )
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
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(KidPalette.sunny, lineWidth: KidThemeConfig.outlineWidth)
        )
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
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(KidPalette.grape, lineWidth: KidThemeConfig.outlineWidth)
        )
    }
}