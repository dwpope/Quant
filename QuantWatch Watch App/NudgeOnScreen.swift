//
//  NudgeOnScreen.swift
//  QuantWatch Watch App
//
//  A nudge on the app's own screen.
//

import SwiftUI

/// A nudge that came with the app in front (2026-11-09, session 7). Dave saw no notification
/// while looking at the app, only felt its taps, so the app shows the nudge itself.
struct NudgeOnScreen: Identifiable, Equatable {
    let id = UUID()
    let body: String
    let arrivedAt: Date
    /// "Break" for the walk line (2026-12-02 fix wave), else "Posture Check".
    var title: String = NudgeMessage.notificationTitle
}

/// The nudge's line, large, over the app's screen, as its notification would show it.
struct NudgeOnScreenView: View {
    let nudge: NudgeOnScreen
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Label(nudge.title,
                      systemImage: nudge.title == NudgeMessage.breakTitle ? "figure.walk" : "figure.stand")
                    .font(.headline)
                    .foregroundStyle(.yellow)
                Text(nudge.body)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(nudge.arrivedAt, style: .time)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button("Done") { dismiss() }
            }
            .padding(.horizontal, 4)
        }
    }
}

/// "How alert are you?" or "Eating?" on the app's own screen (2026-12-07). With the app open,
/// watchOS gives them only a small banner, easy to miss with the wrist down: none of the four
/// prompts on 12-03 was answered. Off the screen when it's answered and has said so, when the phone
/// closes it, or when its 5 minutes are up; the tiles and the notification still answer it.
struct QuestionOnScreen: Identifiable, Equatable {
    enum Kind: Equatable {
        case alertness(withTest: Bool)
        case eating
    }

    /// The phone's id for the question.
    let id: TimeInterval
    let kind: Kind
    /// The phone's sending time, seconds since 1970.
    let sentAt: TimeInterval
    /// What happens next, once answered: "Test ready on your phone" or "Logged".
    var answered: String?

    var title: String {
        switch kind {
        case .alertness: return AlertnessRemote.title
        case .eating: return EatingRemote.title
        }
    }

    /// When the screen stops asking: the phone closes the question then anyway.
    var endsAt: Date {
        Date(timeIntervalSince1970: sentAt + (kind == .eating ? EatingRemote.openFor : AlertnessRemote.openFor))
    }
}

/// The question, large, with a big button per answer, over whatever the app was showing.
struct QuestionOnScreenView: View {
    let question: QuestionOnScreen
    @ObservedObject var sessionDelegate: WatchSessionDelegate

    var body: some View {
        Group {
            if let answered = question.answered {
                Label(answered, systemImage: "checkmark.circle.fill")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .task {
                        try? await Task.sleep(for: .seconds(2))
                        sessionDelegate.questionOnScreenDone(id: question.id)
                    }
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        Text(question.title)
                            .font(.headline)
                            .foregroundStyle(.yellow)
                            .multilineTextAlignment(.center)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                                  spacing: 8) {
                            answers
                        }
                    }
                }
                .task(id: question.id) {
                    let left = question.endsAt.timeIntervalSinceNow
                    if left > 0 { try? await Task.sleep(for: .seconds(left)) }
                    if !Task.isCancelled { sessionDelegate.questionOnScreenDone(id: question.id) }
                }
            }
        }
    }

    @ViewBuilder private var answers: some View {
        switch question.kind {
        case .alertness:
            ForEach(WatchRating.allCases) { rating in
                answer(rating.title) { _ = sessionDelegate.rateFromTiles(rating) }
            }
        case .eating:
            ForEach(EatingAnswer.allCases, id: \.self) { answer in
                self.answer(answer.title) { sessionDelegate.answerEatingFromScreen(answer, id: question.id) }
            }
        }
    }

    private func answer(_ title: String, send: @escaping () -> Void) -> some View {
        Button(action: send) {
            Text(title)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(TileStyle(colour: .gray))
        .frame(height: 52)
    }
}

/// The one sheet over the app: a question, else a nudge.
enum OnScreen: Identifiable {
    case nudge(NudgeOnScreen)
    case question(QuestionOnScreen)

    var id: String {
        switch self {
        case .nudge(let nudge): return "nudge-\(nudge.id)"
        case .question(let question): return "question-\(question.id)"
        }
    }
}
