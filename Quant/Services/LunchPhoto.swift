import Combine
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import PostureLogic
import UniformTypeIdentifiers

/// The eating check's photo (2026-12-02): one camera frame, turned upright, scaled so its short
/// side is 280 px (its long side at most 1568, Jev's limits) and saved as a JPEG at quality 0.6.
/// It goes to the Jev proxy and is never saved or logged.
nonisolated enum LunchPhoto {
    static let shortSide: CGFloat = 280
    static let longSideLimit: CGFloat = 1568
    static let quality: CGFloat = 0.6

    /// Nil if the frame can't be drawn or encoded.
    static func jpeg(from pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> Data? {
        let upright = CIImage(cvPixelBuffer: pixelBuffer).oriented(orientation)
        let extent = upright.extent
        let scale = min(shortSide / min(extent.width, extent.height), longSideLimit / max(extent.width, extent.height))
        let width = (extent.width * scale).rounded(), height = (extent.height * scale).rounded()
        let scaled = upright
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: width / extent.width, y: height / extent.height))
        guard let image = CIContext().createCGImage(scaled, from: CGRect(x: 0, y: 0, width: width, height: height))
        else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image,
                                   [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

/// Takes the next camera frame as the eating check's photo (2026-12-02), from whichever camera
/// feeds the pipeline: Front Face's ARFrame image or Front (2D)'s capture buffer, both arriving as
/// `InputFrame.pixelBuffer`. No frame is held until one is asked for, so the camera's buffers
/// aren't kept from it; the JPEG is made on a utility queue, off the main thread and the camera's.
nonisolated final class LunchPhotoTaker: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: (request: Int, continuation: CheckedContinuation<Data?, Never>)?
    private var requests = 0
    private var taken = 0
    /// Frames taken as photos, for tests.
    var photosTaken: Int {
        lock.lock()
        defer { lock.unlock() }
        return taken
    }

    /// Watches the frames for a request; the subscription lasts as long as the returned value.
    func watch(_ frames: AnyPublisher<InputFrame, Never>) -> AnyCancellable {
        frames.sink { [weak self] frame in self?.offer(frame) }
    }

    /// The next frame with a picture, as a JPEG, or nil if none comes within `seconds` (the camera
    /// stopped) or it can't be encoded. A new request gives up on any earlier one still waiting.
    func nextPhoto(within seconds: TimeInterval) async -> Data? {
        await withCheckedContinuation { continuation in
            lock.lock()
            let earlier = waiting?.continuation
            requests += 1
            let request = requests
            waiting = (request, continuation)
            lock.unlock()
            earlier?.resume(returning: nil)
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds) { [weak self] in
                self?.giveUp(request)
            }
        }
    }

    private func offer(_ frame: InputFrame) {
        guard let buffer = frame.pixelBuffer else { return }
        lock.lock()
        guard let request = waiting else { lock.unlock(); return }
        waiting = nil
        taken += 1
        lock.unlock()
        let handover = Handover(buffer: buffer, orientation: frame.visionOrientation)
        DispatchQueue.global(qos: .utility).async {
            request.continuation.resume(returning: LunchPhoto.jpeg(from: handover.buffer, orientation: handover.orientation))
        }
    }

    /// The frame passed to the encoding queue. Unchecked: the buffer is only read there, and
    /// nothing here touches it again.
    private struct Handover: @unchecked Sendable {
        let buffer: CVPixelBuffer
        let orientation: CGImagePropertyOrientation
    }

    private func giveUp(_ request: Int) {
        lock.lock()
        guard let given = waiting, given.request == request else { lock.unlock(); return }
        waiting = nil
        lock.unlock()
        given.continuation.resume(returning: nil)
    }
}
