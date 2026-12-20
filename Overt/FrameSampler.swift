import CoreMedia

/// Decides which camera frames become timelapse frames, and when each one plays.
///
/// It keeps one frame per `interval` seconds of study time, starting at 1 s, and
/// doubles the interval after every minute of output (1s → 2s → 4s …). Frames
/// already written are never touched, so clip length grows roughly with the
/// logarithm of study time: 30 min ≈ 1 min of video, 1.5 h ≈ 2 min, 3.5 h ≈ 3 min.
struct FrameSampler {
    static let outputFPS: Int32 = 30
    static let framesPerStep: Int64 = 60 * Int64(outputFPS)

    private(set) var interval: Double = 1
    private(set) var frameCount: Int64 = 0
    private var nextCaptureTime = -Double.infinity

    /// Returns where this frame goes in the clip, or nil if it should be dropped.
    mutating func sample(at captureTime: Double) -> CMTime? {
        guard captureTime >= nextCaptureTime else { return nil }
        // A little slack so camera timing jitter doesn't skip a whole interval.
        nextCaptureTime = captureTime + interval * 0.95

        let outputTime = CMTime(value: frameCount, timescale: Self.outputFPS)
        frameCount += 1
        if frameCount % Self.framesPerStep == 0 { interval *= 2 }
        return outputTime
    }

    /// Length of the clip written so far.
    var duration: CMTime { CMTime(value: frameCount, timescale: Self.outputFPS) }
}
