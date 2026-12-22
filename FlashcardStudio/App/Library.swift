import Foundation
import UIKit

/// The app's own notes, in its folder in the Files app: "Decks" holds the notes, "Review log" the history.
/// Folders are copied in. The folder they came from is only read, never written.
final class Library: NoteStorage {
    struct Contents { var notes: [Note], history: [LogEntry], problems: [String] }
    struct Imported { var added = 0, kept = 0, failed: [String] = [] }
    struct Unreadable: LocalizedError { let name: String; var errorDescription: String? { "\(name) could not be read." } }

    private let files = FileManager.default
    let decks: URL, log: URL

    init(root: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) {
        decks = root.appendingPathComponent("Decks", isDirectory: true)
        log = root.appendingPathComponent("Review log", isDirectory: true)
    }

    /// This device's name in the history, so two devices never write the same file.
    private let device: String = {
        let key = "device"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = "iphone-\(UUID().uuidString.prefix(6).lowercased())"
        UserDefaults.standard.set(id, forKey: key)
        return id
    }()

    // MARK: Reading

    /// The notes in a folder and its subfolders, by their path in it. A file still in iCloud counts under its own name.
    private func markdown(in folder: URL, path: String = "") -> [(path: String, url: URL)] {
        let items = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return items.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }.flatMap { item -> [(path: String, url: URL)] in
            var name = item.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
            guard !name.hasPrefix(".") else { return [] }
            if (try? item.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return markdown(in: item, path: path + name + "/") }
            return name.lowercased().hasSuffix(".md") ? [(path + name, folder.appendingPathComponent(name))] : []
        }
    }

    func load(_ syntax: CardSyntax) -> Contents {
        var notes: [Note] = [], problems: [String] = []
        for (path, url) in markdown(in: decks) {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { problems.append(path); continue }
            notes.append(Note(path: path, text: text, syntax: syntax))
        }
        let history = markdown(in: log).flatMap { (try? String(contentsOf: $0.url, encoding: .utf8)).map(LogFile.read) ?? [] }.sorted { $0.t < $1.t }
        return Contents(notes: notes, history: history, problems: problems)
    }

    // MARK: Copying in

    /// Copies a folder's notes in. A note that is already here stays as it is, with its schedule.
    func importFolder(_ folder: URL) -> Imported {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        var result = Imported()
        let home = decks.appendingPathComponent(folder.lastPathComponent, isDirectory: true)
        for (path, url) in markdown(in: folder) {
            let target = home.appendingPathComponent(path)
            if files.fileExists(atPath: target.path) { result.kept += 1; continue }
            var data: Data?, error: NSError?
            // Also brings down a file that is still in iCloud
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { data = try? Data(contentsOf: $0) }
            guard let data, String(data: data, encoding: .utf8) != nil else { result.failed.append(path); continue }
            do {
                try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: target, options: .withoutOverwriting)
                result.added += 1
            } catch { result.failed.append(path) }
        }
        return result
    }

    func addSample() throws {
        for (path, text) in sampleNotes {
            let target = decks.appendingPathComponent(path)
            guard !files.fileExists(atPath: target.path) else { continue }
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: target, options: .withoutOverwriting)
        }
    }

    // MARK: Writing

    private func change(_ url: URL, _ change: (String?) -> String?) throws -> Bool {
        let exists = files.fileExists(atPath: url.path)
        var old: String?
        if exists {
            guard let text = String(data: try Data(contentsOf: url), encoding: .utf8) else { throw Unreadable(name: url.lastPathComponent) }
            old = text
        }
        guard let new = change(old) else { return false }
        if !exists { try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true) }
        try Data(new.utf8).write(to: url, options: .atomic)
        return true
    }

    func edit(_ path: String, _ edit: (String) -> String?) throws -> Bool {
        try change(decks.appendingPathComponent(path)) { $0.flatMap(edit) }
    }
    func add(front: String, back: String, to path: String, syntax: CardSyntax) throws -> Bool {
        try change(decks.appendingPathComponent(path)) { Note.adding(front: front, back: back, to: $0 ?? "", syntax: syntax) }
    }
    private func logFile(_ time: Millis) -> URL { log.appendingPathComponent(LogFile.name(time, device: device)) }
    func record(_ entry: LogEntry) throws { _ = try change(logFile(entry.t)) { LogFile.adding(entry, to: $0, device: device) } }
    func unrecord(_ entry: LogEntry) throws { _ = try change(logFile(entry.t)) { $0.flatMap { LogFile.removing(entry, from: $0) } } }
}
