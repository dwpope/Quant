import Combine
import PostureLogic
import SwiftUI
import UIKit

/// The reaction test's screen (2026-12-02): black, then white at random moments, and Dave taps as
/// fast as he can for 3 minutes. No number is shown at any point, only "Logged" at the end.
///
/// Timing is the whole point, so the tap is read at touch-down (`UITouch.timestamp`) and the run
/// is driven by a display link: a signal's onset is the frame it is first drawn on. Both are on
/// the uptime clock and each is converted once to the log's clock by `FrameClock`.
///
/// Only a touch on Start starts it, and "Not now" and Cancel sit in a bar below the tap area
/// (2026-12-02 fix wave): any touch used to start the test, and Cancel sat in the tap area's top
/// corner, where a stray tap during the run threw the test away.
struct ReactionTestView: View {
    let seconds: Int
    /// Start touched: the run began, and the presenter holds judging (Task 5, 2026-12-02).
    let onStart: () -> Void
    let onFinish: (ReactionTestSummary) -> Void
    /// "Not now" before Start: nothing ran, so there is no summary and the view logs nothing.
    let onDecline: () -> Void

    @StateObject private var driver = ReactionTestDriver()
    @Environment(\.scenePhase) private var scenePhase

    init(seconds: Int = 180, onStart: @escaping () -> Void = {},
         onFinish: @escaping (ReactionTestSummary) -> Void, onDecline: @escaping () -> Void) {
        self.seconds = seconds
        self.onStart = onStart
        self.onDecline = onDecline
        self.onFinish = onFinish
    }

    /// The surface's own coordinates, which its touches are read in.
    private static let surfaceSpace = "reactionTestSurface"

    var body: some View {
        VStack(spacing: 0) {
            ReactionTestSurface(driver: driver)
                .overlay { stageLabel }
                .coordinateSpace(.named(Self.surfaceSpace))
                .ignoresSafeArea(edges: .top)
            HStack {
                Spacer()
                if driver.stage != .logged {
                    Button(driver.stage == .ready ? "Not now" : "Cancel") {
                        if driver.stage == .ready { onDecline() } else { driver.abort() }
                    }
                        .font(.footnote)
                        .foregroundStyle(.gray)
                        .padding()
                }
            }
            .frame(minHeight: 56)
        }
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            driver.onStart = onStart
            driver.onFinish = onFinish
            driver.seconds = seconds
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { driver.abort() }
        }
        .onDisappear { driver.abort() }
        .statusBarHidden()
    }

    @ViewBuilder private var stageLabel: some View {
        switch driver.stage {
        case .ready:
            // Looks like a button but the surface takes the tap, so the run starts at touch-down,
            // and only inside its frame.
            Text("Start")
                .font(.title2.weight(.semibold))
                .padding(.horizontal, 40)
                .padding(.vertical, 14)
                .background(Color.accentColor, in: Capsule())
                .foregroundStyle(.white)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.surfaceSpace)) } action: {
                    driver.startFrame = $0
                }
        case .running:
            EmptyView()
        case .logged:
            Text("Logged").font(.title2).foregroundStyle(.white)
        }
    }
}

/// Runs a `ReactionTestRun` from a display link and tells the surface when to be white.
@MainActor
final class ReactionTestDriver: ObservableObject {
    enum Stage { case ready, running, logged }

    @Published private(set) var stage: Stage = .ready
    var onStart: (() -> Void)?
    var onFinish: ((ReactionTestSummary) -> Void)?
    var seconds = 180
    /// The Start capsule's frame in the surface's coordinates, once laid out. Until then nothing
    /// starts the run.
    var startFrame: CGRect?
    fileprivate weak var surface: ReactionTestSurfaceView?

    private var run: ReactionTestRun?
    private var link: CADisplayLink?

    /// Starts at the Start tap's touch-down; the first gap runs from it.
    private func start(atUptime uptime: TimeInterval) {
        guard stage == .ready else { return }
        run = ReactionTestRun(seconds: seconds, startedAt: FrameClock.shared.calendarSeconds(fromUptime: uptime))
        stage = .running
        surface?.isStarted = true
        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        onStart?()
    }

    /// A touch-down, `UITouch.timestamp` on the uptime clock, at `point` in the surface. Before the
    /// run only a touch on Start counts; during it, any touch is a response.
    func touch(atUptime uptime: TimeInterval, at point: CGPoint) {
        if stage == .ready {
            if startFrame?.contains(point) == true { start(atUptime: uptime) }
            return
        }
        guard stage == .running else { return }
        run?.tap(at: FrameClock.shared.calendarSeconds(fromUptime: uptime))
        render()
    }

    fileprivate func step(targetUptime: TimeInterval) {
        guard stage == .running else { return }
        run?.tick(at: FrameClock.shared.calendarSeconds(fromUptime: targetUptime))
        render()
        if run?.phase == .finished { finish() }
    }

    /// Cancelled, or left the foreground: over at once and incomplete.
    func abort() {
        guard stage == .running else { return }
        run?.abort(at: Date().timeIntervalSince1970)
        finish()
    }

    private func render() {
        if case .showing = run?.phase { surface?.isSignalShowing = true } else { surface?.isSignalShowing = false }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        surface?.isSignalShowing = false
        guard let summary = run?.summary else { return }
        run = nil
        stage = .logged
        onFinish?(summary)   // at once, so the line is written; "Logged" stays up until the presenter dismisses (2 s, Task 4)
    }

    deinit { link?.invalidate() }
}

/// Holds the driver weakly, so the display link (which retains its target) never keeps it alive.
private final class DisplayLinkProxy: NSObject {
    private weak var driver: ReactionTestDriver?
    init(_ driver: ReactionTestDriver) { self.driver = driver }

    @MainActor @objc func step(_ link: CADisplayLink) {
        guard let driver else { link.invalidate(); return }
        driver.step(targetUptime: link.targetTimestamp)
    }
}

/// The whole-screen input: black, white while a signal shows, and a tap read at touch-down.
private struct ReactionTestSurface: UIViewRepresentable {
    let driver: ReactionTestDriver

    func makeUIView(context: Context) -> ReactionTestSurfaceView {
        let view = ReactionTestSurfaceView()
        view.driver = driver
        driver.surface = view
        return view
    }

    func updateUIView(_ view: ReactionTestSurfaceView, context: Context) {}
}

fileprivate final class ReactionTestSurfaceView: UIView {
    weak var driver: ReactionTestDriver?

    var isSignalShowing = false {
        didSet { if isSignalShowing != oldValue { backgroundColor = isSignalShowing ? .white : .black } }
    }

    /// Before the run starts the surface is the Start button.
    var isStarted = false {
        didSet { accessibilityLabel = isStarted ? Self.testLabel : "Start the reaction test"
                 accessibilityTraits = isStarted ? [.allowsDirectInteraction] : [.button] }
    }
    private static let testLabel = "Reaction test: tap when the screen turns white"

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isMultipleTouchEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "Start the reaction test"
        accessibilityTraits = [.button]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { driver?.touch(atUptime: touch.timestamp, at: touch.location(in: self)) }
    }
}
