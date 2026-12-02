//
//  ContentView.swift
//  Quant
//
//  Created by Learning on 27/12/2025.
//

import SwiftUI
import PostureLogic

struct ContentView: View {
    @EnvironmentObject var appModel: AppModel
    @State private var showSettings = false
    @State private var showVisualization = false
    /// The reaction test's screens (2026-12-02). Shown once nothing else is presented: a cover
    /// can't go up over the settings sheet or the figure, so those close first.
    @State private var showReactionTest = false

    /// Height of the diagnostics panel, measured live. While the panel is collapsed, the cards
    /// start below it instead of under its top line.
    @State private var panelHeight: CGFloat = 0

    /// Mirrors the panel's own expanded state. Expanded, the panel is a diagnostics view that
    /// covers the cards on purpose. Pushing the cards below it put them under the bottom icons.
    @AppStorage(DiagnosticsPanel.expandedKey) private var panelExpanded = true

    /// The phone on its side (2026-11-11): little room down and plenty across, so the panel takes
    /// the left half and the cards or the calibration the right, instead of the cards starting
    /// below the panel.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    private var sideBySide: Bool { verticalSizeClass == .compact }

    /// Width of the panel's row, measured live; side by side, the panel takes half of it.
    @State private var panelRowWidth: CGFloat = 0
    private var sidePanelWidth: CGFloat? {
        sideBySide && panelRowWidth > 0 ? (panelRowWidth - 16) / 2 : nil
    }
    /// How far the right half starts past the left edge of the screen's padding.
    private var rightHalfInset: CGFloat { sidePanelWidth.map { 16 + $0 } ?? 0 }

    /// Silence nudges for a while, or resume them. The bell is struck through while silenced.
    /// Checked every 30 s, so the icon comes back on its own when the silence ends.
    private var silenceMenu: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let until = appModel.nudgesSilencedUntil.flatMap { $0 > context.date ? $0 : nil }
            Menu {
                if let until {
                    Text("Nudges silenced until \(until.formatted(date: .omitted, time: .shortened))")
                    Button("Resume nudges", systemImage: "bell") { appModel.resumeNudges() }
                }
                ForEach(AppModel.silenceOptionsMinutes, id: \.self) { minutes in
                    Button(Self.silenceLabel(minutes: minutes)) {
                        appModel.silenceNudges(forMinutes: minutes)
                    }
                }
            } label: {
                Image(systemName: until == nil ? "bell" : "bell.slash.fill")
                    .font(.title2)
                    .padding(10)
                    .background(.ultraThinMaterial)
                    .clipShape(Circle())
            }
            .accessibilityLabel(until == nil ? "Silence nudges" : "Nudges silenced")
            .accessibilityShowsLargeContentViewer()
        }
    }

    private static func silenceLabel(minutes: Int) -> String {
        minutes < 60 ? "Silence for \(minutes) min"
            : minutes == 60 ? "Silence for 1 hour" : "Silence for \(minutes / 60) hours"
    }

    /// Which main screen shows: debug while the measurements are tuned, or the calm view
    /// (2026-10-20). Switched from the top right of either; kept across launches.
    @AppStorage(MainScreenStyle.storageKey) private var screenStyle = MainScreenStyle.initial

    var body: some View {
        Group {
            switch screenStyle {
            case .debug:
                debugScreen
            case .calm:
                CalmScreen(appModel: appModel,
                           onSettings: { showSettings = true },
                           onSwitch: switchScreen)
            }
        }
        // On both screens, above whichever shows (2026-11-23).
        .overlay(alignment: .top) {
            if appModel.seatChangeQuestion != nil {
                SeatChangePrompt(onRecalibrate: { appModel.answerSeatChange(.recalibrate) },
                                 onDismiss: { appModel.answerSeatChange(.dismiss) })
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.default, value: appModel.seatChangeQuestion != nil)
        .sheet(isPresented: $showSettings, onDismiss: showReactionTestIfWaiting) {
            CalibrationSettingsView()
        }
        .fullScreenCover(isPresented: $showVisualization, onDismiss: showReactionTestIfWaiting) {
            PostureVisualizationView()
        }
        // The test, from its offer to "Put me back on the stand". The calibration after it starts
        // only once the phone is back on the stand, when this has closed.
        .fullScreenCover(isPresented: $showReactionTest) {
            ReactionTestCover(appModel: appModel)
        }
        .onChange(of: appModel.reactionTestStage != nil) { _, testOn in
            if !testOn {
                showReactionTest = false
            } else if showSettings || showVisualization {
                showSettings = false
                showVisualization = false
            } else {
                showReactionTest = true
            }
        }
    }

    /// A test offered while the settings or the figure were up shows once they've closed.
    private func showReactionTestIfWaiting() {
        if appModel.reactionTestStage != nil { showReactionTest = true }
    }

    /// At once, without a crossfade: with the camera shown, a fade would put both screens'
    /// previews on the one camera session together.
    private func switchScreen() {
        screenStyle = screenStyle.other
    }

    private var debugScreen: some View {
        ZStack {
            // Thermal warning overlays
            if appModel.thermalLevel == .critical {
                thermalCriticalOverlay
            } else if appModel.thermalLevel >= .serious {
                thermalWarningBanner
            }

            if appModel.showCameraPreview {
                switch appModel.cameraMode {
                case .rearDepth:
                    CameraPreviewView(session: appModel.arService.session)
                        .ignoresSafeArea()
                case .front2D:
                    FrontCameraPreviewView(session: appModel.frontService.captureSession)
                        .ignoresSafeArea()
                    // The points it tracks, and what's measured from them (2026-11-22).
                    if let tracked = appModel.trackedPoints {
                        PoseOverlayView(keypoints: tracked.keypoints, orientation: tracked.orientation,
                                        baseline: appModel.needsCalibration ? nil : appModel.baseline,
                                        reading: tracked.reading)
                            .ignoresSafeArea()
                    }
                case .frontFace:
                    CameraPreviewView(session: appModel.arFaceService.session)
                        .ignoresSafeArea()
                }
            }

            if (appModel.cameraMode == .front2D && appModel.frontCameraBlocked)
                || (appModel.cameraMode == .frontFace && appModel.faceCameraBlocked) {
                CameraPermissionView {
                    Task { await appModel.retryFrontCamera() }
                }
                .padding(.leading, rightHalfInset)
            } else if appModel.cameraMode == .rearDepth && appModel.rearCameraStatus != .ok {
                RearCameraProblemView(status: appModel.rearCameraStatus) {
                    Task { await appModel.retryRearCamera() }
                }
                .padding(.leading, rightHalfInset)
            } else if appModel.needsCalibration {
                CalibrationView(appModel: appModel)
                    .padding(.leading, rightHalfInset)
            } else {
                monitoringView
                    .padding(.leading, rightHalfInset)
            }

            // Diagnostics panel, top-leading, with the icon controls pinned below it.
            //
            // The controls live in a bottom safe-area inset rather than after a Spacer, so the
            // panel is offered only the height above them. The panel scrolls when its content is
            // taller than that (see ScrollableHUD). Before this, the panel was a fixed-height
            // VStack: on an iPhone 15 Pro, Jev results made it taller than the screen, and it
            // spilled off both ends and pushed Recalibrate out of reach.
            //
            // Recalibrate now lives in the panel's top line. The bottom row keeps icon buttons
            // only, which have a fixed size and cannot be squeezed to one letter wide.
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    DebugOverlayView(appModel: appModel)
                        .frame(maxWidth: sidePanelWidth)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            panelHeight = $0
                        }
                    Spacer(minLength: 0)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                    panelRowWidth = $0
                }
                Spacer(minLength: 0)
            }
            .safeAreaInset(edge: .bottom, spacing: 12) {
                // Four icons, capped at the largest size before the accessibility sizes, as the
                // system caps its own bars (2026-10-19): at the largest sizes they were wider than
                // the phone, and pushed the whole screen off both edges. A long press shows a
                // button's name and icon large instead.
                HStack(spacing: 12) {
                    Spacer(minLength: 0)

                    silenceMenu

                    Button {
                        showVisualization = true
                    } label: {
                        Image(systemName: "cube.transparent")
                            .font(.title2)
                            .padding(10)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("Posture visualization")
                    .accessibilityShowsLargeContentViewer()

                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.title2)
                            .padding(10)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("Settings")
                    .accessibilityShowsLargeContentViewer()

                    Button {
                        appModel.showCameraPreview.toggle()
                    } label: {
                        Image(systemName: appModel.showCameraPreview ? "eye.fill" : "eye.slash")
                            .font(.title2)
                            .padding(10)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel(appModel.showCameraPreview ? "Hide camera preview" : "Show camera preview")
                    .accessibilityShowsLargeContentViewer()
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .padding()
        }
    }

    @State private var showStoredData = false
    @State private var storedDataNoticeDismissed = false
    @State private var showDrinks = false

    private var olderStoredBytes: Int64 {
        StoredData.olderThan(days: AppModel.storedDataNoticeDays, in: appModel.storedData)
            .reduce(0) { $0 + $1.bytes }
    }

    private var monitoringView: some View {
        ScrollView {
            VStack(spacing: 12) {
                PostureCard(
                    postureState: appModel.postureState,
                    trackingQuality: appModel.trackingQuality,
                    coaching: appModel.slouchCoaching,
                    headTurned: appModel.headTurned
                )

                // When you sat well and when you slouched, today (2026-10-13).
                PostureTimelineCard()

                // Today's water from Apple Health, over the same span (2026-11-17).
                HydrationCard(hydration: appModel.hydration, onTap: { showDrinks = true })

                // From the scan at launch: data older than a month, until dismissed.
                if !storedDataNoticeDismissed, olderStoredBytes > 0 {
                    StoredDataCard(olderBytes: olderStoredBytes,
                                   onTap: { showStoredData = true },
                                   onDismiss: { storedDataNoticeDismissed = true })
                }
            }
            .padding(.horizontal, 16)
            // Side by side, level with the panel's top.
            .padding(.vertical, sideBySide ? 16 : 24)
        }
        // Clears the collapsed panel: it sits 16pt below the safe area, and the cards keep a
        // 12pt gap under it after their own 24pt of padding. Side by side it isn't above them.
        .contentMargins(.top, panelExpanded || sideBySide ? 0 : panelHeight + 4, for: .scrollContent)
        // Side by side the last card can scroll up clear of the icons.
        .contentMargins(.bottom, sideBySide ? 60 : 0, for: .scrollContent)
        .sheet(isPresented: $showStoredData) {
            NavigationStack { StoredDataView() }
        }
        .sheet(isPresented: $showDrinks) {
            DrinksListView(hydration: appModel.hydration)
        }
    }

    private var thermalWarningBanner: some View {
        VStack {
            HStack {
                Image(systemName: "thermometer.sun.fill")
                    .foregroundStyle(.orange)
                Text("Reduced accuracy \u{2014} device is warm")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .padding(.top, 60)

            Spacer()
        }
    }

    private var thermalCriticalOverlay: some View {
        ZStack {
            Color.black.opacity(0.7)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                Image(systemName: "thermometer.sun.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.red)
                Text("Cooling down...")
                    .font(.title2)
                    .foregroundStyle(.white)
                Text("Detection paused to prevent overheating")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
                ProgressView()
                    .tint(.white)
                    .padding(.top, 8)
            }
        }
    }
}

/// The reaction test's screens over the whole app (2026-12-02): the offer, the test and "Logged",
/// then "Put me back on the stand" until the phone is still on it. No score at any point.
private struct ReactionTestCover: View {
    @ObservedObject var appModel: AppModel

    var body: some View {
        if appModel.reactionTestStage == .returning {
            ZStack {
                Color.black.ignoresSafeArea()
                Text("Put me back on the stand")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding()
            }
            .statusBarHidden()
        } else {
            ReactionTestView(seconds: appModel.reactionTest?.seconds ?? appModel.reactionTestSeconds,
                             onStart: { appModel.startReactionTest() },
                             onFinish: { appModel.finishReactionTest($0) },
                             onDecline: { appModel.declineReactionTest() })
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppModel())
}
