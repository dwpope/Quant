//
//  TilesView.swift
//  QuantWatch Watch App
//
//  The first screen: every button Dave taps during a session, in one scrolling grid.
//

import SwiftUI

/// All the tiles in one scroll (2026-12-04; they were two fixed pages). The four ratings come first,
/// as the two-week report needs them, then what else Dave marks. Yawn, Silence, Calibrate and Camera are a
/// scroll down; a row is always cut off at the bottom, so it's clear there is more.
struct TilesView: View {
    @ObservedObject var sessionDelegate: WatchSessionDelegate
    /// "Test ready on your phone" or "Logged", after a tile answered a prompt.
    @State private var answered: String?

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                TileGrid(sessionDelegate: sessionDelegate, answered: $answered,
                         rowHeight: TileGrid.rowHeight(fitting: geometry.size.height))
            }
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
    let rowHeight: CGFloat
    /// The tile that just took a tap, to show a tick for a second.
    @State private var justTapped: String?
    @State private var choosingSilence = false

    private static let spacing: CGFloat = 4

    /// About four rows, and part of the next.
    static func rowHeight(fitting height: CGFloat) -> CGFloat {
        max(36, (height - spacing * 4 - 10) / 4)
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: 2),
                  spacing: Self.spacing) {
            ForEach(WatchRating.allCases) { rating in
                mark(rating.title, symbol: nil) { rate(rating) }
            }
            mark(.movedSeat)
            mark(.lookingDown)
            mark(.craning)
            mark("Eating", symbol: "fork.knife") { sessionDelegate.tapEating() }
            mark(.yawning)
            silenceTile
                .frame(height: rowHeight)

            Button { sessionDelegate.sendCalibrateRequest() } label: {
                label("Calibrate", symbol: "scope")
            }
            .buttonStyle(TileStyle(colour: .accentColor, filled: true))
            .frame(height: rowHeight)
            .disabled(!sessionDelegate.isConnected)

            Button {
                sessionDelegate.setCameraPreview(show: !sessionDelegate.phoneShowsCamera)
            } label: {
                label("Camera", symbol: sessionDelegate.phoneShowsCamera ? "eye.slash" : "eye")
            }
            .buttonStyle(TileStyle(colour: .blue, filled: true))
            .frame(height: rowHeight)
            .disabled(!sessionDelegate.isPhoneReachable)
            .accessibilityLabel(Text(CameraPreviewRemote.buttonTitle(phoneShows: sessionDelegate.phoneShowsCamera)))
        }
        .sheet(isPresented: $choosingSilence) {
            NavigationStack { SilenceNudgesView(sessionDelegate: sessionDelegate) }
        }
    }

    private func mark(_ mark: SessionMark) -> some View {
        self.mark(mark.title, symbol: mark.symbol) { sessionDelegate.sendMark(mark) }
    }

    /// A plain tile that sends something and ticks for a second.
    private func mark(_ title: String, symbol: String?, send: @escaping () -> Void) -> some View {
        Button {
            send()
            justTapped = title
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                if justTapped == title { justTapped = nil }
            }
        } label: {
            label(title, symbol: justTapped == title ? "checkmark" : symbol)
        }
        .buttonStyle(TileStyle(colour: .gray))
        .frame(height: rowHeight)
        .accessibilityLabel(Text(title))
    }

    private func label(_ title: String, symbol: String?) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.7)
        }
        .font(.footnote)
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
