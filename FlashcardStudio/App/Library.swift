import Foundation
import UIKit

/// The app's own notes, in its folder in the Files app: "Decks" holds the notes, "Review log" the history.
/// Folders are copied in. The folder they came from is only read, never written.
final class Library: NoteStorage {
    struct Contents { var notes: [Note], history: [LogEntry], problems: [String] }
    struct Imported { var notes = 0, changed = 0, same = 0, added = 0, removed = 0, failed: [String] = [] }
    struct Unreadable: LocalizedError { let name: String; var errorDescription: String? { "\(name) could not be read." } }

    private let files = FileManager.default
    let decks: URL, log: URL
    /// Each note as it was last copied in, to tell what was changed here from what was changed there
    private let copied: URL
    /// A note as it was before an update, one folder a day
    private let before: URL

    init(root: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) {
        decks = root.appendingPathComponent("Decks", isDirectory: true)
        log = root.appendingPathComponent("Review log", isDirectory: true)
        before = root.appendingPathComponent("Before updates", isDirectory: true)
        copied = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Copied", isDirectory: true)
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
        let found = markdown(in: decks)
        // Thousands of cards take a moment, so the notes are read side by side
        var read = [Note?](repeating: nil, count: found.count)
        read.withUnsafeMutableBufferPointer { places in
            nonisolated(unsafe) let places = places
            DispatchQueue.concurrentPerform(iterations: found.count) { at in
                guard let text = try? String(contentsOf: found[at].url, encoding: .utf8) else { return }
                places[at] = Note(path: found[at].path, text: text, syntax: syntax)
            }
        }
        let notes = read.compactMap { $0 }, problems = zip(found, read).filter { $0.1 == nil }.map(\.0.path)
        let history = markdown(in: log).flatMap { (try? String(contentsOf: $0.url, encoding: .utf8)).map(LogFile.read) ?? [] }.sorted { $0.t < $1.t }
        return Contents(notes: notes, history: history, problems: problems)
    }

    // MARK: Copying in

    /// The folders that were copied in before, by name, so they can be read again for an update.
    private var folders: [String: Data] {
        get { UserDefaults.standard.dictionary(forKey: "folders") as? [String: Data] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "folders") }
    }
    func foldersToUpdate() -> [URL] {
        folders.keys.sorted().compactMap { name in
            var isOld = false
            return folders[name].flatMap { try? URL(resolvingBookmarkData: $0, bookmarkDataIsStale: &isOld) }
        }
    }

    private func put(_ text: String, _ url: URL) throws {
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    /// Copies a folder's notes in. A note that is already here gets the new text and keeps its progress; the old version is kept too.
    func importFolder(_ folder: URL, _ syntax: CardSyntax, now: Millis, step: @escaping (Int, Int) -> Void) -> Imported {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        if let mark = try? folder.bookmarkData() { folders[folder.lastPathComponent] = mark }
        var result = Imported()
        let home = decks.appendingPathComponent(folder.lastPathComponent, isDirectory: true)
        let found = markdown(in: folder)
        for (at, (path, url)) in found.enumerated() {
            step(at + 1, found.count)
            let target = home.appendingPathComponent(path), place = folder.lastPathComponent + "/" + path, base = copied.appendingPathComponent(place)
            var data: Data?, error: NSError?
            // Also brings down a file that is still in iCloud
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { data = try? Data(contentsOf: $0) }
            guard let data, let newer = String(data: data, encoding: .utf8) else { result.failed.append(path); continue }
            do {
                if files.fileExists(atPath: target.path) {
                    guard let mine = String(data: try Data(contentsOf: target), encoding: .utf8) else { throw Unreadable(name: path) }
                    let merged = Note.merging(newer, over: mine, base: try? String(contentsOf: base, encoding: .utf8), syntax: syntax)
                    if merged.text == mine { result.same += 1 } else {
                        let old = before.appendingPathComponent(Day.of(now)).appendingPathComponent(place)
                        // The first version of the day is the one to go back to
                        if !files.fileExists(atPath: old.path) { try put(mine, old) }
                        try put(merged.text, target)
                        result.changed += 1
                        result.added += merged.added
                        result.removed += merged.removed
                    }
                } else {
                    try put(newer, target)
                    result.notes += 1
                }
                try put(newer, base)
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
