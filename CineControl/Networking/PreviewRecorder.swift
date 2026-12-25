import AVFoundation
import Photos
import UIKit

/// Records the clean live view preview directly to an H.264 MP4 clip on the iPhone/iPad.
/// Improved from R8Control Recorder.swift with NSLock thread safety, temp-file cleanup, and memory safety.
final class PreviewRecorder {

    private let lock = NSLock()
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var start: CFTimeInterval = 0
    private var size = CGSize.zero
    private var activeURL: URL?
    private(set) var isRecording = false

    func begin() {
        lock.lock()
        isRecording = true
        writer = nil
        input = nil
        adaptor = nil
        activeURL = nil
        lock.unlock()
    }

    func append(_ image: CGImage) {
        lock.lock()
        defer { lock.unlock() }
        guard isRecording else { return }

        if writer == nil {
            let evenW = max(2, (image.width / 2) * 2)
            let evenH = max(2, (image.height / 2) * 2)
            setUpLocked(width: evenW, height: evenH)
        }
        guard let input = input,
              let adaptor = adaptor,
              input.isReadyForMoreMediaData,
              let pool = adaptor.pixelBufferPool else { return }

        var made: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard status == kCVReturnSuccess, let buffer = made else { return }

        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer),
           let ctx = CGContext(
                data: base,
                width: Int(size.width),
                height: Int(size.height),
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
           ) {
            ctx.draw(image, in: CGRect(origin: .zero, size: size))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])

        let pts = CMTime(seconds: max(0, CACurrentMediaTime() - start), preferredTimescale: 600)
        adaptor.append(buffer, withPresentationTime: pts)
    }

    private func setUpLocked(width: Int, height: Int) {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("cinecontrol-proxy-\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: url)
        guard let w = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return }

        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        i.expectsMediaDataInRealTime = true
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: attrs)
        guard w.canAdd(i) else { return }
        w.add(i)
        guard w.startWriting() else { return }
        w.startSession(atSourceTime: .zero)

        writer = w
        input = i
        adaptor = a
        activeURL = url
        size = CGSize(width: width, height: height)
        start = CACurrentMediaTime()
    }

    func finish(_ done: @escaping (String) -> Void) {
        lock.lock()
        isRecording = false
        let w = writer
        let i = input
        let url = activeURL
        writer = nil
        input = nil
        adaptor = nil
        activeURL = nil
        lock.unlock()

        guard let writerObj = w, let inputObj = i, let outputURL = url else {
            DispatchQueue.main.async { done("Proxy: nothing recorded") }
            return
        }

        inputObj.markAsFinished()
        writerObj.finishWriting {
            PHPhotoLibrary.shared().performChanges({
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: outputURL)
            }) { ok, err in
                try? FileManager.default.removeItem(at: outputURL)
                DispatchQueue.main.async {
                    if ok {
                        done("Proxy clip saved to Photos")
                    } else {
                        done(err?.localizedDescription ?? "Could not save proxy clip")
                    }
                }
            }
        }
    }
}
