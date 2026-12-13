import AVFoundation
import SwiftUI

@Observable
final class CameraManager {
    let session = AVCaptureSession()
    var latestReading: ClockReading?
    var statusMessage = "Point camera at a clock"

    private let videoOutput = AVCaptureVideoDataOutput()
    private let captureQueue = DispatchQueue(label: "camera.frame.queue")
    private let readerService = ClockReaderService()
    private var sampleBufferDelegate: SampleBufferDelegate?

    init() {
        sampleBufferDelegate = SampleBufferDelegate { [weak self] pixelBuffer in
            Task { @MainActor in
                await self?.processFrame(pixelBuffer)
            }
        }
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted { self.configureSession() }
            }
        default:
            statusMessage = "Camera access denied in Settings."
        }
    }

    private func configureSession() {
        let delegate = sampleBufferDelegate
        captureQueue.async {
            guard self.session.inputs.isEmpty else {
                self.session.startRunning()
                return
            }

            self.session.beginConfiguration()
            self.session.sessionPreset = .hd1280x720

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                self.session.commitConfiguration()
                return
            }
            self.session.addInput(input)

            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.setSampleBufferDelegate(delegate, queue: self.captureQueue)
            if self.session.canAddOutput(self.videoOutput) {
                self.session.addOutput(self.videoOutput)
            }

            self.session.commitConfiguration()
            self.session.startRunning()
        }
    }

    private func processFrame(_ pixelBuffer: CVPixelBuffer) async {
        if let result = await readerService.readClock(from: pixelBuffer) {
            latestReading = result
            statusMessage = result.clockDetected
                ? "\(result.formattedTime) (\(result.clockType))"
                : "Scanning for a clock..."
        }
    }
}

private nonisolated final class SampleBufferDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let onFrame: @Sendable (CVPixelBuffer) -> Void
    private var lastAnalyzedTime = Date.distantPast

    init(onFrame: @escaping @Sendable (CVPixelBuffer) -> Void) {
        self.onFrame = onFrame
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Throttle to ~1 scan every 1.2 seconds
        let now = Date()
        guard now.timeIntervalSince(lastAnalyzedTime) >= 1.2 else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        lastAnalyzedTime = now
        onFrame(pixelBuffer)
    }
}
