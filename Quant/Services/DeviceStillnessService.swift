import CoreMotion
import Foundation
import PostureLogic

/// The device's motion, for telling when the phone is back on its stand after a reaction test
/// (2026-12-02). Behind a protocol so tests can send motion by hand.
protocol DeviceStillnessSource: AnyObject {
    /// Starts sending, on the main queue, the rotation rate's magnitude (rad/s), the user
    /// acceleration's magnitude (g), gravity in the phone's frame and the sample's time in seconds
    /// since 1970.
    func start(_ handler: @escaping (Double, Double, StandReturnDetector.Gravity, TimeInterval) -> Void)
    func stop()
    /// Sends gravity once, from the next sample, on the main queue (2026-12-02 fix wave): read at
    /// Start, while the phone is still on its stand.
    func readGravity(_ handler: @escaping (StandReturnDetector.Gravity) -> Void)
}

/// `CMMotionManager` device motion at 10 Hz. Sends nothing where there's no device motion (the
/// simulator); the app gives up waiting after 5 minutes either way. One stream serves both the
/// one-off gravity read and the stand's wait, and stops when neither wants it.
final class DeviceStillnessService: DeviceStillnessSource {
    // Teardown only releases stored properties. `nonisolated`, as on every main-actor class
    // AppModel owns: the isolated-deinit shim corrupts the heap in XCTest's dealloc path.
    nonisolated deinit {}

    private lazy var manager = CMMotionManager()
    private var sampleHandler: ((Double, Double, StandReturnDetector.Gravity, TimeInterval) -> Void)?
    private var gravityHandler: ((StandReturnDetector.Gravity) -> Void)?

    func start(_ handler: @escaping (Double, Double, StandReturnDetector.Gravity, TimeInterval) -> Void) {
        sampleHandler = handler
        startUpdates()
    }

    func stop() {
        sampleHandler = nil
        stopIfUnwanted()
    }

    func readGravity(_ handler: @escaping (StandReturnDetector.Gravity) -> Void) {
        gravityHandler = handler
        startUpdates()
    }

    private func startUpdates() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 0.1
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let r = motion.rotationRate, a = motion.userAcceleration, g = motion.gravity
            // Device motion is stamped on the uptime clock: converted once, here.
            let t = FrameClock.shared.calendarSeconds(fromUptime: motion.timestamp)
            let rotation = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()
            let acceleration = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            let gravity = StandReturnDetector.Gravity(x: g.x, y: g.y, z: g.z)
            MainActor.assumeIsolated {   // delivered on .main
                self?.deliver(rotation: rotation, acceleration: acceleration, gravity: gravity, at: t)
            }
        }
    }

    private func deliver(rotation: Double, acceleration: Double, gravity: StandReturnDetector.Gravity,
                         at t: TimeInterval) {
        if let once = gravityHandler {
            gravityHandler = nil
            once(gravity)
        }
        sampleHandler?(rotation, acceleration, gravity, t)
        stopIfUnwanted()
    }

    private func stopIfUnwanted() {
        guard sampleHandler == nil, gravityHandler == nil else { return }
        manager.stopDeviceMotionUpdates()
    }
}
