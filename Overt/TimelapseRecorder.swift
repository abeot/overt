import AVFoundation

/// Front camera → FrameSampler → HEVC file. Only kept frames ever reach the encoder.
final class TimelapseRecorder: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum RecorderError: Error { case noCamera, cannotConfigure }

    let captureSession = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "overt.recorder")
    private var camera: AVCaptureDevice?

    // Touched only on `queue`.
    private var writer: AVAssetWriter?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var sampler = FrameSampler()

    /// Turns the camera on at normal frame rate, so you can line up the shot. Nothing is saved yet.
    func startPreview() throws {
        if camera == nil { try configureCamera() }
        resume()
    }

    /// Starts saving the timelapse. Call after `startPreview()`.
    func startRecording(writingTo url: URL) throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        // Write a playable fragment every 5 s of clip, so a crash loses only the end of it.
        // That's 10 min of study at first, and more as the sampler's interval doubles.
        writer.movieFragmentInterval = CMTime(seconds: 5, preferredTimescale: 600)

        // Low bitrate HEVC: the scene barely changes, and quality isn't a priority.
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: 1280,
            AVVideoHeightKey: 720,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000],
        ])
        input.expectsMediaDataInRealTime = true
        // Camera frames arrive landscape. The app is portrait-only, so tag the file to play
        // rotated 90° clockwise (matching the preview) instead of rotating every frame's pixels.
        input.transform = CGAffineTransform(rotationAngle: .pi / 2)
        writer.add(input)
        // Must be created before startWriting(), or AVFoundation throws.
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        guard writer.startWriting() else { throw writer.error ?? RecorderError.cannotConfigure }
        writer.startSession(atSourceTime: .zero)

        // The frame callback reads these on `queue`, so set them there.
        queue.async {
            self.sampler = FrameSampler()
            self.writer = writer
            self.adaptor = adaptor
        }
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
        self.camera = camera
    }

    /// Slowest frame rate the sensor allows while the screen is dark; normal rate while
    /// you can see the preview, so it isn't choppy. The sampler drops the extra frames.
    func setLowFrameRate(_ low: Bool) {
        queue.async {
            guard let camera = self.camera, (try? camera.lockForConfiguration()) != nil else { return }
            let slowest = camera.activeFormat.videoSupportedFrameRateRanges.min(by: { $0.minFrameRate < $1.minFrameRate })
            // .invalid restores the camera's default frame rate.
            let duration = low ? slowest?.maxFrameDuration ?? .invalid : .invalid
            camera.activeVideoMinFrameDuration = duration
            camera.activeVideoMaxFrameDuration = duration
            camera.unlockForConfiguration()
        }
    }
}
