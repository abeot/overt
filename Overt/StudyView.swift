import SwiftData
import SwiftUI

/// Pick a subject, then start a session.
struct StudyView: View {
    @Query(sort: \Session.startedAt, order: .reverse) private var sessions: [Session]
    @State private var subject = ""
    @State private var isRecording = false
    @FocusState private var isTyping: Bool

    private var trimmedSubject: String { subject.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Previously used subjects, most recent first.
    private var recentSubjects: [String] {
        var seen = Set<String>()
        return sessions.map(\.subject).filter { seen.insert($0).inserted }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("What are you studying?") {
                    TextField("Subject", text: $subject)
                        .focused($isTyping)
                        .submitLabel(.done)
                }
                if !recentSubjects.isEmpty {
                    Section("Recent") {
                        ForEach(recentSubjects, id: \.self) { recent in
                            Button(recent) {
                                subject = recent
                                isTyping = false
                            }
                        }
                    }
                }
                Section {
                    Button("Start studying") {
                        isTyping = false
                        isRecording = true
                    }
                    .disabled(trimmedSubject.isEmpty)
                }
            }
            .scrollDismissesKeyboard(.immediately)  // swipe down to hide the keyboard
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isTyping = false }
                }
            }
            .navigationTitle("Study")
            .fullScreenCover(isPresented: $isRecording) {
                RecordingView(subject: trimmedSubject)
            }
        }
    }
}
