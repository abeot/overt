import AVFoundation
import Combine
import SwiftUI

/// The live session: camera preview, timer and controls.
struct RecordingView: View {
    let subject: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var recorder = TimelapseRecorder()
    @State private var fileName = UUID().uuidString + ".mov"
    @State private var startedAt: Date?  // nil until you tap Start
    @State private var isCameraReady = false
    @State private var studied: TimeInterval = 0
    @State private var segmentStart: Date?
    @State private var errorMessage: String?
    @State private var isStopping = false
    @State private var isDimmed = false
    @State private var dimTask: Task<Void, Never>?
    @State private var userBrightness: CGFloat = 0.5
    @State private var brightnessTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            // The preview stays attached (so waking is instant) but stops drawing frames while dark.
            CameraPreview(session: recorder.captureSession, isLive: !isDimmed).ignoresSafeArea()
            if !isDimmed {
                controls.transition(.opacity)  // also stops the timer redrawing while dark
            }
            // Fades over everything; once opaque, the screen is pure black (OLED pixels off).
            Color.black.ignoresSafeArea()
                .opacity(isDimmed ? 1 : 0)
                .allowsHitTesting(false)
        }
        .background(Color.black)
        // Fade out slowly, wake up quickly.
        .animation(.easeInOut(duration: isDimmed ? Self.fadeOut : 0.3), value: isDimmed)
        .contentShape(Rectangle())
        .onTapGesture(perform: wake)
        .statusBarHidden(isDimmed)
        .persistentSystemOverlays(isDimmed ? .hidden : .automatic)
        .task { await begin() }
        .onDisappear(perform: endScreenSaver)
        // Leaving the app or a phone call stops the camera, so pause the session too.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { pause() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureSession.wasInterruptedNotification)
            .receive(on: DispatchQueue.main)) { _ in pause() }
    }

    private var controls: some View {
        VStack {
            VStack(spacing: 4) {
                Text(subject).font(.headline)
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    Text(Duration.seconds(elapsed(at: timeline.date)).formatted(.time(pattern: .hourMinuteSecond)))
                        .font(.largeTitle.monospacedDigit())
                }
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }
            }
            .padding()
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))

            Spacer()

            HStack(spacing: 16) {
                if startedAt == nil {
                    Button("Start", action: startRecording)
                        .disabled(!isCameraReady)
                    Button("Cancel", role: .cancel) { Task { await stop() } }
                } else {
                    if segmentStart != nil {
                        Button("Pause", action: pause)
                    } else {
                        Button("Resume", action: resume)
                    }
                    Button("Stop", role: .destructive) { Task { await stop() } }
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isStopping)
        }
        .padding()
    }

    private func elapsed(at now: Date) -> TimeInterval {
        studied + (segmentStart.map { now.timeIntervalSince($0) } ?? 0)
    }

    /// Shows the camera so you can line up the shot. Recording waits for Start.
    private func begin() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            errorMessage = "Camera access is off. Turn it on in Settings › Overt."
            return
        }
        do {
            try recorder.startPreview()
            isCameraReady = true
        } catch {
            errorMessage = "Couldn't start the camera: \(error.localizedDescription)"
        }
    }

    private func startRecording() {
        do {
            try recorder.startRecording(writingTo: Storage.directory.appendingPathComponent(fileName))
            startedAt = Date()
            segmentStart = startedAt
            UIApplication.shared.isIdleTimerDisabled = true  // auto-lock would stop the camera
            wake()
        } catch {
            errorMessage = "Couldn't start recording: \(error.localizedDescription)"
        }
    }

    /// Turns the camera off but keeps the file open. Paused time isn't counted.
    private func pause() {
        guard let segmentStart else { return }
        studied += Date().timeIntervalSince(segmentStart)
        self.segmentStart = nil
        recorder.pause()
        endScreenSaver()  // let the phone auto-lock normally while paused
    }

    private func resume() {
        guard segmentStart == nil else { return }
        recorder.resume()
        segmentStart = Date()
        UIApplication.shared.isIdleTimerDisabled = true
        wake()
    }

    private func stop() async {
        guard !isStopping else { return }
        isStopping = true
        if let segmentStart { studied += Date().timeIntervalSince(segmentStart) }
        segmentStart = nil
        endScreenSaver()
        let saved = await recorder.finish()
        if let startedAt, studied >= 1 {
            context.insert(Session(subject: subject, startedAt: startedAt, studiedSeconds: studied,
                                   videoFile: saved ? fileName : nil))
        }
        dismiss()
    }
}

extension RecordingView {
    static let fadeOut: Double = 1.5

    /// Shows the controls, then goes black again after a few seconds.
    private func wake() {
        setDimmed(false)
        dimTask?.cancel()
        guard segmentStart != nil else { return }  // stay awake while paused or stopped
        dimTask = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { setDimmed(true) }
        }
    }

    private func setDimmed(_ dim: Bool) {
        guard dim != isDimmed else { return }
        brightnessTask?.cancel()
        if dim {
            userBrightness = UIScreen.main.brightness
            brightnessTask = Task { await rampBrightness(to: 0, over: Self.fadeOut) }
        } else {
            UIScreen.main.brightness = userBrightness  // restore at once so waking feels instant
        }
        recorder.setLowFrameRate(dim)
        isDimmed = dim
    }

    /// Brightness can't be animated directly, so step it down in small increments.
    private func rampBrightness(to target: CGFloat, over seconds: Double) async {
        let steps = 30
        let start = UIScreen.main.brightness
        for step in 1...steps {
            try? await Task.sleep(for: .seconds(seconds / Double(steps)))
            if Task.isCancelled { return }
            UIScreen.main.brightness = start + (target - start) * CGFloat(step) / CGFloat(steps)
        }
    }

    private func endScreenSaver() {
        dimTask?.cancel()
        setDimmed(false)
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

/// Shows the live camera feed.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var isLive = true

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        view.previewLayer.connection?.isEnabled = isLive
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
