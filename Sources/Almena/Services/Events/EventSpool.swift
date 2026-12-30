import Foundation

/// Receives the events of one session through files that only this user can read.
/// Each one is deleted as soon as it is read. There is no network involved.
@MainActor
final class EventSpool {
    let folder: URL
    private var source: DispatchSourceFileSystemObject?
    private let receive: (Data, String?) -> Void
    private static let maxBytes = 8_000_000

    nonisolated static let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent("almena-\(ProcessInfo.processInfo.processIdentifier)")

    init(id: UUID, root: URL = EventSpool.root, receive: @escaping (Data, String?) -> Void) {
        folder = root.appendingPathComponent(id.uuidString)
        self.receive = receive
    }

    func start() throws {
        guard source == nil else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.drain() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    func drain() {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys),
                                                                   options: .skipsHiddenFiles)) ?? []
        let dated = files.map { file -> (URL, Date, Int) in
            let values = try? file.resourceValues(forKeys: keys)
            return (file, values?.contentModificationDate ?? .distantPast, values?.fileSize ?? 0)
        }
        for (file, _, size) in dated.sorted(by: { $0.1 < $1.1 }) {
            let data = size <= Self.maxBytes ? try? Data(contentsOf: file) : nil
            try? FileManager.default.removeItem(at: file)
            // Permissions carry a ticket, because their sender waits for an answer.
            let name = file.lastPathComponent
            let ticket = name.hasPrefix("q") ? String(name.dropFirst()) : nil
            if let data { receive(data, ticket) } else if let ticket { release(ticket) }
        }
    }

    func answer(_ ticket: String, with data: Data) {
        let draft = folder.appendingPathComponent(".d\(ticket)")
        guard (try? data.write(to: draft)) != nil else { return }
        _ = rename(draft.path, folder.appendingPathComponent(".a\(ticket)").path)
    }

    /// Nobody will answer from here: the terminal decides.
    func release(_ ticket: String) { unlink(folder.appendingPathComponent(".w\(ticket)").path) }

    func stop() {
        source?.cancel()
        source = nil
        try? FileManager.default.removeItem(at: folder)
    }
}
