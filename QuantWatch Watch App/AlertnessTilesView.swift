//
//  AlertnessTilesView.swift
//  QuantWatch Watch App
//
//  The second screen: rate your alertness unprompted, or mark eating.
//

import SwiftUI

/// Four ratings and Eating on one screen, no scrolling (2026-12-02). A tap with no prompt behind it
/// is a self-started rating; with a prompt open it answers that prompt, and the page says what
/// happens next for two seconds (2026-12-02 fix wave). Eating is a mark. The tiles are plain: the
/// design forbids a colour that grades the answers.
struct AlertnessTilesView: View {
    @ObservedObject var sessionDelegate: WatchSessionDelegate
    /// The tile that just took a tap (a rating's raw value, or "eating"), to show a tick for a second.
    @State private var justTapped: String?
    /// "Test ready on your phone" or "Logged", after a tile answered a prompt.
    @State private var answered: String?

    private let spacing: CGFloat = 4
    private let eating = "eating"

    var body: some View {
        GeometryReader { geometry in
            let rowHeight = max(36, (geometry.size.height - spacing * 2) / 3)
            let columns = [GridItem(.flexible(), spacing: spacing), GridItem(.flexible(), spacing: spacing)]
            VStack(spacing: spacing) {
                LazyVGrid(columns: columns, spacing: spacing) {
                    ForEach(WatchRating.allCases) { rating in
                        Button { tap(rating.rawValue) { rate(rating) } } label: {
                            tile(title: rating.title, symbol: justTapped == rating.rawValue ? "checkmark" : nil)
                        }
                        .buttonStyle(TileStyle(colour: .gray))
                        .frame(height: rowHeight)
                        .accessibilityLabel(Text(rating.title))
                    }
                }
                Button { tap(eating) { sessionDelegate.tapEating() } } label: {
                    tile(title: "Eating", symbol: justTapped == eating ? "checkmark" : "fork.knife")
                }
                .buttonStyle(TileStyle(colour: .gray))
                .frame(height: rowHeight)
                .accessibilityLabel(Text("Eating"))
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
        .navigationTitle("Alert?")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func rate(_ rating: WatchRating) {
        guard let says = sessionDelegate.rateFromTiles(rating) else { return }
        answered = says
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if answered == says { answered = nil }
        }
    }

    private func tile(title: String, symbol: String?) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func tap(_ key: String, send: () -> Void) {
        send()
        justTapped = key
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if justTapped == key { justTapped = nil }
        }
    }
}
