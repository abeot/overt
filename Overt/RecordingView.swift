import AVFoundation
import SwiftUI

/// The live session: camera preview, timer and controls.
struct RecordingView: View {
    let subject: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var recorder = TimelapseRecorder()
    @State private var fileName = UUID().uuidString + ".mov"
    @State private var startedAt = Date()
    @State private var studied: TimeInterval = 0
    @State private var segmentStart: Date?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: recorder.captureSession).ignoresSafeArea()
            controls
        }
        .task { await begin() }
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

            Button("Stop", role: .destructive) { Task { await stop() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
        .padding()
    }

    private func elapsed(at now: Date) -> TimeInterval {
        studied + (segmentStart.map { now.timeIntervalSince($0) } ?? 0)
    }

    private func begin() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            errorMessage = "Camera access is off. Turn it on in Settings › Overt."
            return
        }
        do {
            try recorder.start(writingTo: Storage.directory.appendingPathComponent(fileName))
            startedAt = Date()
            segmentStart = startedAt
        } catch {
            errorMessage = "Couldn't start the camera: \(error.localizedDescription)"
        }
    }

    private func stop() async {
        if let segmentStart { studied += Date().timeIntervalSince(segmentStart) }
        segmentStart = nil
        let saved = await recorder.finish()
        if studied >= 1 {
            context.insert(Session(subject: subject, startedAt: startedAt, studiedSeconds: studied,
                                   videoFile: saved ? fileName : nil))
        }
        dismiss()
    }
}

/// Shows the live camera feed.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
