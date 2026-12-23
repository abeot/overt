import CoreMedia

/// Decides which camera frames become timelapse frames, and when each one plays.
///
/// It keeps one frame per `interval` seconds of study time, starting at 4 s, and
/// doubles the interval after every 10 s of output (4s → 8s → 16s …). Frames
/// already written are never touched, so clip length grows roughly with the
/// logarithm of study time: 20 min ≈ 10 s of video, 1 h ≈ 20 s, 2 h 20 min ≈ 30 s.
struct FrameSampler {
    static let outputFPS: Int32 = 30
    static let framesPerStep: Int64 = 10 * Int64(outputFPS)

    private(set) var interval: Double = 4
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
