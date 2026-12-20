import AVFoundation

/// Front camera → FrameSampler → HEVC file. Only kept frames ever reach the encoder.
final class TimelapseRecorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum RecorderError: Error { case noCamera, cannotConfigure }

    let captureSession = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "overt.recorder")
    private var rotationAngle: CGFloat = 90
    private var isConfigured = false

    // Touched only on `queue` once recording starts.
    private var writer: AVAssetWriter?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var sampler = FrameSampler()

    func start(writingTo url: URL) throws {
        if !isConfigured {
            try configureCamera()
            isConfigured = true
        }

        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // Write a playable fragment every minute, so a crash loses at most a minute.
        writer.movieFragmentInterval = CMTime(seconds: 60, preferredTimescale: 600)

        // Low bitrate HEVC: the scene barely changes, and quality isn't a priority.
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: 1280,
            AVVideoHeightKey: 720,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000],
        ])
        input.expectsMediaDataInRealTime = true
        // Rotate with metadata instead of rotating every frame's pixels.
        input.transform = CGAffineTransform(rotationAngle: rotationAngle * .pi / 180)
        writer.add(input)
        // Must be created before startWriting(), or AVFoundation throws.
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        guard writer.startWriting() else { throw writer.error ?? RecorderError.cannotConfigure }
        writer.startSession(atSourceTime: .zero)

        self.writer = writer
        self.adaptor = adaptor
        self.sampler = FrameSampler()
        resume()
    }

    /// Turns the camera fully off; the file stays open.
    func pause() {
        queue.async { self.captureSession.stopRunning() }
    }

    func resume() {
        queue.async { self.captureSession.startRunning() }
    }

    /// Stops the camera and closes the file. Returns false (and deletes the file) if nothing was saved.
    func finish() async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                self.captureSession.stopRunning()
                guard let writer = self.writer, let adaptor = self.adaptor else {
                    return continuation.resume(returning: false)
                }
                self.writer = nil
                self.adaptor = nil

                guard self.sampler.frameCount > 0 else {
                    writer.cancelWriting()
                    try? FileManager.default.removeItem(at: writer.outputURL)
                    return continuation.resume(returning: false)
                }
                adaptor.assetWriterInput.markAsFinished()
                writer.endSession(atSourceTime: self.sampler.duration)
                writer.finishWriting {
                    let ok = writer.status == .completed
                    if !ok { try? FileManager.default.removeItem(at: writer.outputURL) }
                    continuation.resume(returning: ok)
                }
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Drop frames as early as possible: most never get past these checks.
        guard let adaptor, adaptor.assetWriterInput.isReadyForMoreMediaData else { return }
        let captureTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard let outputTime = sampler.sample(at: captureTime),
              let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        adaptor.append(pixels, withPresentationTime: outputTime)
    }

    private func configureCamera() throws {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else {
            throw RecorderError.noCamera
        }
        let input = try AVCaptureDeviceInput(device: camera)

        captureSession.beginConfiguration()
        captureSession.sessionPreset = .hd1280x720
        guard captureSession.canAddInput(input), captureSession.canAddOutput(output) else {
            captureSession.commitConfiguration()
            throw RecorderError.cannotConfigure
        }
        captureSession.addInput(input)
        // The camera's native format, so frames need no conversion.
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        captureSession.addOutput(output)
        captureSession.commitConfiguration()

        // Ask the sensor for the fewest frames it can deliver.
        if let slowest = camera.activeFormat.videoSupportedFrameRateRanges.min(by: { $0.minFrameRate < $1.minFrameRate }) {
            try camera.lockForConfiguration()
            camera.activeVideoMinFrameDuration = slowest.maxFrameDuration
            camera.activeVideoMaxFrameDuration = slowest.maxFrameDuration
            camera.unlockForConfiguration()
        }

        rotationAngle = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
            .videoRotationAngleForHorizonLevelCapture
    }
}
