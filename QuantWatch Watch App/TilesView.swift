//
//  TilesView.swift
//  QuantWatch Watch App
//
//  The first screen: every button Dave taps during a session, in one scrolling grid.
//

import SwiftUI

/// All the tiles in one scroll (2026-12-04; they were two fixed pages). The four ratings come first,
/// as the two-week report needs them, then what else Dave marks. The rest are a scroll down.
struct TilesView: View {
    @ObservedObject var sessionDelegate: WatchSessionDelegate
    /// "Test ready on your phone" or "Logged", after a tile answered a prompt.
    @State private var answered: String?

    var body: some View {
        ScrollView {
            TileGrid(sessionDelegate: sessionDelegate, answered: $answered)
        }
        .overlay {
            if let answered {
                Text(answered)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.black.opacity(0.85))
            }
        }
        .navigationTitle("Aware")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The grid inside the scroll. A rating tapped with no prompt behind it is a self-started one; with a
/// prompt open it answers that prompt. The ratings are plain: the design forbids a colour that grades
/// the answers. Silence, Calibrate and Camera are filled, so they don't read as marks; Silence turns
/// orange while one is on.
struct TileGrid: View {
    @ObservedObject var sessionDelegate: WatchSessionDelegate
    @Binding var answered: String?
    @State private var choosingSilence = false

    /// Wide enough that a tap off a tile's edge lands on nothing, not on its neighbour.
    private static let spacing: CGFloat = 8

    /// The same on every Watch. They were 36, 4 apart, and Dave worried about hitting
    /// the wrong one (2026-12-04).
    private static let rowHeight: CGFloat = 52

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: 2),
                  spacing: Self.spacing) {
            ForEach(WatchRating.allCases) { rating in
                mark(rating.title, symbol: nil, key: rating.rawValue) { rate(rating) }
            }
            mark(.movedSeat)
            mark(.lookingDown)
            mark(.craning)
            mark("Eating", symbol: "fork.knife", key: "eating") { sessionDelegate.tapEating() }
            mark(.yawning)
            silenceTile
                .frame(height: Self.rowHeight)

            Button { sessionDelegate.sendCalibrateRequest() } label: {
                label("Calibrate", symbol: "scope")
            }
            .buttonStyle(TileStyle(colour: .blue, filled: true))
            .frame(height: Self.rowHeight)
            .disabled(!sessionDelegate.isConnected)

            Button {
                sessionDelegate.setCameraPreview(show: !sessionDelegate.phoneShowsCamera)
            } label: {
                label("Camera", symbol: sessionDelegate.phoneShowsCamera ? "eye.slash" : "eye")
            }
            .buttonStyle(TileStyle(colour: .blue, filled: true))
            .frame(height: Self.rowHeight)
            .disabled(!sessionDelegate.isPhoneReachable)
            .accessibilityLabel(Text(CameraPreviewRemote.buttonTitle(phoneShows: sessionDelegate.phoneShowsCamera)))
        }
        .sheet(isPresented: $choosingSilence) {
            NavigationStack { SilenceNudgesView(sessionDelegate: sessionDelegate) }
        }
    }

    private func mark(_ mark: SessionMark) -> some View {
        self.mark(mark.title, symbol: mark.symbol, key: mark.rawValue) { sessionDelegate.sendMark(mark) }
    }

    /// A plain tile that sends something (2026-12-07): "…" until the phone says it's logged, a tick
    /// when it does, a clock while the phone is out of reach. Today's count, from the phone, in the
    /// corner.
    private func mark(_ title: String, symbol: String?, key: String, send: @escaping () -> Void) -> some View {
        let now = Date()
        let count = sessionDelegate.tally.count(key, now: now)
        let look = sessionDelegate.tally.look(key, now: now)
        return Button(action: send) {
            label(title, symbol: Self.symbol(for: look) ?? symbol)
                .overlay(alignment: .topTrailing) {
                    if let count {
                        Text("\(count)")
                            .font(.caption2.weight(.bold).monospacedDigit())
                            .padding(.horizontal, 5)
                            .background(Capsule().fill(.white.opacity(0.25)))
                            .padding(4)
                    }
                }
        }
        .buttonStyle(TileStyle(colour: .gray))
        .frame(height: Self.rowHeight)
        .accessibilityLabel(Text(Self.spoken(title, look: look, count: count)))
    }

    /// The symbol a tap's progress shows in place of the tile's own; nil when there's none.
    static func symbol(for look: TileTally.Look) -> String? {
        switch look {
        case .plain: return nil
        case .sending: return "ellipsis"
        case .waiting: return "clock"
        case .logged: return "checkmark"
        }
    }

    static func spoken(_ title: String, look: TileTally.Look, count: Int?) -> String {
        var words = title
        if let count { words += ", \(count) today" }
        switch look {
        case .plain: break
        case .sending: words += ", sending"
        case .waiting: words += ", waiting for the phone"
        case .logged: words += ", logged"
        }
        return words
    }

    private func label(_ title: String, symbol: String?) -> some View {
        VStack(spacing: 2) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .font(.subheadline)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Asks how long for; while a silence is on, says when it ends, and a tap ends it. The phone
    /// holds the silence, so it needs to be in reach.
    private var silenceTile: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let until = sessionDelegate.nudgesSilencedUntil
            let silenced = NudgeSilence.isSilenced(until: until, now: context.date)
            let title = NudgeSilence.tileTitle(until: until, now: context.date)
            Button {
                if silenced { sessionDelegate.resumeNudges() } else { choosingSilence = true }
            } label: {
                label(title, symbol: silenced ? "bell.slash.fill" : "bell.slash")
            }
            .buttonStyle(TileStyle(colour: silenced ? .orange : .blue, filled: true))
            .disabled(!sessionDelegate.isPhoneReachable)
            .accessibilityLabel(Text(silenced ? "Silenced until \(title). Resume." : "Silence"))
        }
    }

    private func rate(_ rating: WatchRating) {
        guard let says = sessionDelegate.rateFromTiles(rating) else { return }
        answered = says
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if answered == says { answered = nil }
        }
    }
}

/// A tile that fills its grid cell exactly. The system's bordered buttons have a taller minimum
/// than a quarter of the smallest screen, so their rows overlapped.
struct TileStyle: ButtonStyle {
    let colour: Color
    var filled = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(filled ? Color.white : colour == .gray ? Color.white : colour)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colour.opacity(filled ? 0.85 : 0.25)))
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
