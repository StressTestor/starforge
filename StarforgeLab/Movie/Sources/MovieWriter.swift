import Accelerate
import AVFoundation
import Foundation

/// The packaged renderer sends one RGB24 frame at a time through the same pipe it uses for FFmpeg.
@main
struct MovieWriter {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static func main() {
        do {
            let args = CommandLine.arguments
            guard args.count == 5, let width = Int(args[1]), let height = Int(args[2]), let fps = Int(args[3]),
                  (64...5000).contains(width), (64...5000).contains(height), (1...60).contains(fps)
            else { throw Failure("Expected width, height, frame rate and a new MP4 path.") }
            let url = URL(fileURLWithPath: args[4])
            guard !FileManager.default.fileExists(atPath: url.path),
                  (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == nil
            else { throw Failure("The movie destination already exists.") }
            // Fast-start encoding can leave an extra .sb-* movie beside the output.
            // Stage inside the render job, including during cancellation, and keep only the MP4.
            let files = FileManager.default
            let work = url.deletingLastPathComponent().appendingPathComponent(".movie-\(UUID())")
            try files.createDirectory(at: work, withIntermediateDirectories: false)
            defer { try? files.removeItem(at: work) }
            let movie = work.appendingPathComponent("loop.mp4")
            try encode(width: width, height: height, fps: fps, url: movie)
            try files.moveItem(at: movie, to: url)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func encode(width: Int, height: Int, fps: Int, url: URL) throws {
        let w = width + width % 2, h = height + height % 2
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let transfer: String
        if #available(macOS 15, *) {
            transfer = AVVideoTransferFunction_IEC_sRGB
        } else {
            transfer = AVVideoTransferFunction_ITU_R_709_2
        }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: transfer,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoAverageBitRateKey: min(96_000_000, max(1_500_000, w * h * fps / 5)),
                AVVideoExpectedSourceFrameRateKey: fps,
                AVVideoAllowFrameReorderingKey: false
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        let rate = CMTimeScale(fps)
        writer.movieTimeScale = rate * 1000
        input.mediaTimeScale = rate * 1000
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        guard writer.canAdd(input) else { throw Failure("This Mac cannot encode this H.264 resolution.") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure("Cannot start the movie.") }
        writer.startSession(atSourceTime: .zero)
        defer { if writer.status == .writing { writer.cancelWriting() } }
        guard let pool = adaptor.pixelBufferPool else { throw Failure("Cannot allocate movie buffers.") }
        let count = width * height * 3
        let rgb = UnsafeMutableRawPointer.allocate(byteCount: count, alignment: 64)
        defer { rgb.deallocate() }
        var frame: Int64 = 0
        while try readFrame(into: rgb, count: count) {
            let deadline = ContinuousClock.now + .seconds(20)
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing, ContinuousClock.now < deadline else {
                    throw writer.error ?? Failure("The H.264 encoder stopped accepting frames.")
                }
                Thread.sleep(forTimeInterval: 0.002)
            }
            try autoreleasepool {
                let buffer = try pixels(rgb, width: width, height: height, pool: pool)
                guard adaptor.append(buffer, withPresentationTime: CMTime(value: frame, timescale: rate))
                else { throw writer.error ?? Failure("Could not append frame \(frame).") }
            }
            frame += 1
        }
        guard frame > 0 else { throw Failure("The renderer sent no frames.") }
        writer.endSession(atSourceTime: CMTime(value: frame, timescale: rate))
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        guard done.wait(timeout: .now() + 60) == .success, writer.status == .completed
        else { throw writer.error ?? Failure("Could not finish the movie.") }
    }

    private static func readFrame(into data: UnsafeMutableRawPointer, count: Int) throws -> Bool {
        var offset = 0
        while offset < count {
            let n = Darwin.read(STDIN_FILENO, data.advanced(by: offset), count - offset)
            if n < 0 && errno == EINTR { continue }
            if n == 0 && offset == 0 { return false }
            guard n > 0 else { throw Failure("Incomplete RGB frame from the renderer.") }
            offset += n
        }
        return true
    }

    private static func pixels(_ rgb: UnsafeMutableRawPointer, width: Int, height: Int,
                               pool: CVPixelBufferPool) throws -> CVPixelBuffer {
        var pixel: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel) == kCVReturnSuccess, let pixel,
              CVPixelBufferLockBaseAddress(pixel, []) == kCVReturnSuccess
        else { throw Failure("Not enough memory for an MP4 frame.") }
        defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
        guard let base = CVPixelBufferGetBaseAddress(pixel) else { throw Failure("Missing movie buffer.") }
        let stride = CVPixelBufferGetBytesPerRow(pixel)
        // Match the even edge padding of the FFmpeg path, including reused buffers.
        if width % 2 != 0 || height % 2 != 0 { memset(base, 0, stride * CVPixelBufferGetHeight(pixel)) }
        var src = vImage_Buffer(data: rgb, height: UInt(height), width: UInt(width), rowBytes: width * 3)
        var dst = vImage_Buffer(data: base, height: UInt(height), width: UInt(width), rowBytes: stride)
        guard vImageConvert_RGB888toBGRA8888(&src, nil, 255, &dst, false, 0) == kvImageNoError
        else { throw Failure("Cannot convert this movie frame to BGRA.") }
        return pixel
    }
}
