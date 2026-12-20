import AVKit
import SwiftData
import SwiftUI

/// Past sessions, newest first.
struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Session.startedAt, order: .reverse) private var sessions: [Session]

    var body: some View {
        NavigationStack {
            List {
                ForEach(sessions) { session in
                    NavigationLink {
                        SessionDetailView(session: session)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(session.subject).font(.headline)
                            Text("\(session.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(formatStudyTime(session.studiedSeconds))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in offsets.map { sessions[$0] }.forEach(delete) }
            }
            .navigationTitle("History")
            .overlay {
                if sessions.isEmpty {
                    ContentUnavailableView("No sessions yet", systemImage: "film.stack",
                                           description: Text("Finished study sessions show up here."))
                }
            }
        }
    }

    private func delete(_ session: Session) {
        if let url = session.videoURL { try? FileManager.default.removeItem(at: url) }
        context.delete(session)
    }
}

/// Watch a session's timelapse, rename its subject, or share the clip.
struct SessionDetailView: View {
    @Bindable var session: Session
    @State private var player: AVPlayer?

    var body: some View {
        Form {
            Section("Subject") {
                TextField("Subject", text: $session.subject)
            }
            if let url = session.videoURL {
                Section("Timelapse") {
                    VideoPlayer(player: player)
                        .aspectRatio(9 / 16, contentMode: .fit)
                    ShareLink(item: url)
                }
            }
        }
        .navigationTitle(formatStudyTime(session.studiedSeconds))
        .onAppear { player = session.videoURL.map { AVPlayer(url: $0) } }
        .onDisappear { player?.pause() }
    }
}
