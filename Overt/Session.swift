import Foundation
import SwiftData

/// One study session: what was studied, for how long, and its timelapse file.
@Model
final class Session {
    var subject: String
    var startedAt: Date
    /// Time actually recorded; paused time is not counted.
    var studiedSeconds: Double
    /// File name inside `Storage.directory`, or nil if no clip was saved.
    var videoFile: String?

    init(subject: String, startedAt: Date, studiedSeconds: Double, videoFile: String?) {
        self.subject = subject
        self.startedAt = startedAt
        self.studiedSeconds = studiedSeconds
        self.videoFile = videoFile
    }

    var videoURL: URL? {
        videoFile.map { Storage.directory.appendingPathComponent($0) }
    }
}

enum Storage {
    /// Where timelapses live. Kept out of iCloud backups to save the user's storage.
    static let directory: URL = {
        var url = URL.applicationSupportDirectory.appendingPathComponent("Timelapses", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }()
}

/// "1h 25m" style study time.
func formatStudyTime(_ seconds: Double) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
}
