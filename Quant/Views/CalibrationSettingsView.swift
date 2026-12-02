//
//  CalibrationSettingsView.swift
//  Quant
//

import SwiftUI
import PostureLogic

struct CalibrationSettingsView: View {
    @EnvironmentObject var appModel: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    // A list at the accessibility text sizes (2026-10-19): a segmented control's
                    // labels don't grow with the text size.
                    if typeSize.isAccessibilitySize {
                        cameraPicker.pickerStyle(.inline)
                    } else {
                        cameraPicker.pickerStyle(.segmented)
                    }
                } header: {
                    Text("Camera")
                        .readableSecondary()
                } footer: {
                    Text("Rear uses LiDAR depth when available. Front (2D) uses pose only. Front (Face) uses TrueDepth for an accurate head pose. Switching requires recalibration.")
                        .readableSecondary()
                }

                Section {
                    SettingSlider(
                        title: "Position Sensitivity",
                        value: String(format: "%.3f", appModel.maxPositionVariance),
                        amount: $appModel.maxPositionVariance, range: 0.01...0.15, step: 0.005,
                        caption: "How still you need to be during calibration")

                    SettingSlider(
                        title: "Angle Sensitivity",
                        value: String(format: "%.1f", appModel.maxAngleVariance) + "\u{00B0}",
                        amount: $appModel.maxAngleVariance, range: 1.0...15.0, step: 0.5,
                        caption: "Torso angle tolerance during calibration")
                } header: {
                    Text("Sensitivity")
                        .readableSecondary()
                } footer: {
                    Text("Higher values make calibration easier to pass.")
                        .readableSecondary()
                }

                Section {
                    SettingSlider(
                        title: "Hold Duration",
                        value: String(format: "%.1fs", appModel.samplingDuration),
                        amount: $appModel.samplingDuration, range: 2.0...10.0, step: 0.5,
                        caption: "How long to hold still while sampling")

                    SettingSlider(
                        title: "Countdown",
                        value: "\(appModel.countdownDuration)s",
                        amount: Binding(
                            get: { Double(appModel.countdownDuration) },
                            set: { appModel.countdownDuration = Int($0) }
                        ),
                        range: 1...5, step: 1,
                        caption: "Seconds before sampling begins")
                } header: {
                    Text("Timing")
                        .readableSecondary()
                }

                Section {
                    Button("Reset to Defaults") {
                        appModel.resetCalibrationSettings()
                    }
                }

                Section {
                    SettingSlider(
                        SharedPostureSettings.forwardCreep,
                        value: String(format: "%.3f", appModel.forwardCreepThreshold),
                        amount: $appModel.forwardCreepThreshold,
                        onEditingChanged: { editing in if !editing { appModel.syncSettingsToWatch() } })

                    SettingSlider(
                        SharedPostureSettings.twist,
                        value: String(format: "%.0f", appModel.twistThreshold) + "\u{00B0}",
                        amount: $appModel.twistThreshold,
                        onEditingChanged: { editing in if !editing { appModel.syncSettingsToWatch() } })

                    SettingSlider(
                        SharedPostureSettings.sideLean,
                        value: String(format: "%.2f", appModel.sideLeanThreshold),
                        amount: $appModel.sideLeanThreshold,
                        onEditingChanged: { editing in if !editing { appModel.syncSettingsToWatch() } })

                    SettingSlider(
                        title: "Drift Grace Period",
                        value: String(format: "%.0fs", appModel.driftingToBadThreshold),
                        amount: $appModel.driftingToBadThreshold, range: 10...300, step: 5,
                        caption: "Seconds before drifting becomes bad",
                        onEditingChanged: { editing in if !editing { appModel.syncSettingsToWatch() } })
                } header: {
                    Text("Posture Detection")
                        .readableSecondary()
                } footer: {
                    Text("Higher values make posture detection more lenient.")
                        .readableSecondary()
                }

                Section {
                    Button("Reset Posture to Defaults") {
                        appModel.resetPostureSettings()
                    }
                }

                Section {
                    NavigationLink("Posture Thresholds") {
                        ThresholdsSettingsView()
                    }
                } header: {
                    Text("Advanced")
                        .readableSecondary()
                } footer: {
                    Text("Fine-tune individual posture metrics and nudge timing.")
                        .readableSecondary()
                }

                Section {
                    Picker("Seat-change question", selection: $appModel.seatChangeMode) {
                        Text("Off").tag(SeatChangeMode.off)
                        Text("Log only").tag(SeatChangeMode.logOnly)
                        Text("Ask").tag(SeatChangeMode.ask)
                    }
                } footer: {
                    Text("When your readings suggest you've moved your seat since calibrating, Ask offers a new calibration and holds nudges until you answer. Log only just notes it in the posture log.")
                        .readableSecondary()
                }

                // The two-week alertness experiment (2026-12-02).
                Section {
                    Picker("Mode", selection: $appModel.alertnessMode) {
                        Text("Off").tag(AlertnessMode.off)
                        Text("Log only").tag(AlertnessMode.logOnly)
                        Text("Prompt").tag(AlertnessMode.prompt)
                    }
                    Picker("Tests a day", selection: $appModel.reactionTestsPerDay) {
                        ForEach(AppModel.reactionTestsPerDayChoices, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Picker("Test length", selection: $appModel.reactionTestSeconds) {
                        ForEach(AppModel.reactionTestSecondsChoices, id: \.self) { Text("\($0 / 60) min").tag($0) }
                    }
                    Button("Start a test now") { appModel.startReactionTestMyself() }
                    Button("Restart the two weeks") { appModel.restartAlertnessCalibration() }
                } header: {
                    Text("Alertness check")
                        .readableSecondary()
                } footer: {
                    Text("Prompt asks on your Watch how alert you are, now and then, and sometimes offers a short reaction test on this iPhone. Log only notes when it would have asked. Tests a day apply for the first two weeks of sessions; changing the test length starts the two weeks again.")
                        .readableSecondary()
                }

                // The eating check (2026-12-02): its own switch, off by default.
                Section {
                    Toggle("Eating check (sends a photo)", isOn: $appModel.lunchCheckEnabled)
                } footer: {
                    Text("While Aware is watching, it sends a small photo every 10 minutes through your Jev proxy to TypeSafe's Jev, to spot when you're eating. Aware and the proxy keep nothing.")
                        .readableSecondary()
                }

                PostureLogFolderSection(folder: appModel.postureLogFolder)

                Section {
                    NavigationLink("Stored Data") {
                        StoredDataView()
                    }
                } footer: {
                    Text("What the app keeps on this iPhone, and deleting older data.")
                        .readableSecondary()
                }
            }
            .navigationTitle("Calibration Settings")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var cameraPicker: some View {
        Picker("Camera", selection: Binding(
            get: { appModel.cameraMode },
            set: { newMode in
                Task { await appModel.switchCameraMode(to: newMode) }
            }
        )) {
            Text("Rear (Depth)").tag(CameraMode.rearDepth)
            Text("Front (2D)").tag(CameraMode.front2D)
            if ARFaceTrackingService.isFaceTrackingSupported {
                Text("Front (Face)").tag(CameraMode.frontFace)
            }
        }
        .labelsHidden()  // the section is headed "Camera"; VoiceOver still names it
    }
}

#Preview {
    CalibrationSettingsView()
        .environmentObject(AppModel())
}
