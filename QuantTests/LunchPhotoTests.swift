import Combine
import CoreVideo
import ImageIO
import XCTest
import PostureLogic
@testable import Quant

/// The lunch check's photo (2026-12-02): one camera frame, turned upright, scaled to 280 px on its
/// short side and saved as a JPEG, and the next frame taken only when one is asked for.
final class LunchPhotoTests: XCTestCase {

    /// A BGRA buffer whose left half is white and right half black.
    private func buffer(width: Int = 1280, height: Int = 720) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        XCTAssertEqual(CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &made),
                       kCVReturnSuccess)
        let buffer = try XCTUnwrap(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let value: UInt8 = x < width / 2 ? 255 : 0
                let p = base + y * row + x * 4
                p[0] = value; p[1] = value; p[2] = value; p[3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }

    private func image(_ data: Data) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg")
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    /// The brightness (0…255) of the pixel at (x, y), from the top left.
    private func brightness(_ image: CGImage, x: Int, y: Int) -> UInt8 {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return pixel[0]
    }

    func test_aWideFrame_becomesA280pxJPEG() throws {
        let data = try XCTUnwrap(LunchPhoto.jpeg(from: try buffer(), orientation: .up))
        let jpeg = try image(data)
        XCTAssertEqual(jpeg.height, 280)
        XCTAssertEqual(jpeg.width, 498)
        XCTAssertGreaterThan(brightness(jpeg, x: 20, y: 140), 200, "the left stays left")
        XCTAssertLessThan(brightness(jpeg, x: 478, y: 140), 50)
        XCTAssertLessThan(data.count, 256 * 1024)
    }

    func test_aFrontFaceFrame_isTurnedUpright() throws {
        // ARKit's face frames are sensor-landscape and say `.right`: turned clockwise to be upright,
        // the left half of the sensor's picture is the top.
        let jpeg = try image(try XCTUnwrap(LunchPhoto.jpeg(from: try buffer(), orientation: .right)))
        XCTAssertEqual(jpeg.width, 280)
        XCTAssertEqual(jpeg.height, 498)
        XCTAssertGreaterThan(brightness(jpeg, x: 140, y: 20), 200)
        XCTAssertLessThan(brightness(jpeg, x: 140, y: 478), 50)
    }

    func test_aVeryLongFrame_keepsItsLongSideWithinJevsLimit() throws {
        let jpeg = try image(try XCTUnwrap(LunchPhoto.jpeg(from: try buffer(width: 2000, height: 300), orientation: .up)))
        XCTAssertLessThanOrEqual(jpeg.width, 1568)
        XCTAssertGreaterThanOrEqual(jpeg.height, 235)
    }

    // MARK: The next frame

    func test_takesTheNextFrame_whenAsked() async throws {
        let frames = PassthroughSubject<InputFrame, Never>()
        let taker = LunchPhotoTaker()
        let watching = taker.watch(frames.eraseToAnyPublisher())
        let frame = InputFrame(timestamp: 0, pixelBuffer: try buffer(), depthMap: nil, cameraIntrinsics: nil,
                               visionOrientation: .right)
        let photo = Task { await taker.nextPhoto(within: 5) }
        // Until the request is waiting, a frame is passed over; keep offering them.
        for _ in 0..<100 {
            frames.send(frame)
            try await Task.sleep(nanoseconds: 20_000_000)
            if taker.photosTaken > 0 { break }
        }
        let taken = await photo.value
        let data = try XCTUnwrap(taken)
        XCTAssertEqual(try image(data).width, 280, "turned by the frame's orientation")
        withExtendedLifetime(watching) {}
    }

    func test_noFrame_givesNothing_inTime() async {
        let taker = LunchPhotoTaker()
        let watching = taker.watch(Empty<InputFrame, Never>(completeImmediately: false).eraseToAnyPublisher())
        let photo = await taker.nextPhoto(within: 0.1)
        XCTAssertNil(photo)
        withExtendedLifetime(watching) {}
    }

    func test_aFrameWithNoPicture_isPassedOver() async throws {
        let frames = PassthroughSubject<InputFrame, Never>()
        let taker = LunchPhotoTaker()
        let watching = taker.watch(frames.eraseToAnyPublisher())
        let photo = Task { await taker.nextPhoto(within: 0.3) }
        for _ in 0..<10 {
            frames.send(InputFrame(timestamp: 0, pixelBuffer: nil, depthMap: nil, cameraIntrinsics: nil))
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let data = await photo.value
        XCTAssertNil(data, "a replay's frames carry no picture")
        withExtendedLifetime(watching) {}
    }
}
