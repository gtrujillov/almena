//
//  LocalTextFile.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import Foundation
import Darwin

enum LocalTextFile {
    // macOS exposes its temporary directories through /var and /tmp. Resolve
    // just those system aliases, keeping O_NOFOLLOW_ANY for the remaining path.
    static func localPath(_ url: URL) -> String {
        let path = url.path
        if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") { return "/private" + path }
        return path
    }

    enum Issue: LocalizedError {
        case unsafe, tooLarge(Int), encoding
        var errorDescription: String? {
            switch self {
            case .unsafe: return L("Choose a regular local file, without links or redirected paths.")
            case .tooLarge(let limit): return L("The file is larger than {0}.", Int64(limit).formatted(.byteCount(style: .file).locale(Localizer.shared.locale)))
            case .encoding: return L("Only UTF-8 text without null characters is supported.")
            }
        }
    }

    // Validate the open descriptor and cap the bytes read, even if the file grows.
    static func read(_ url: URL, limit: Int) throws -> String {
        guard url.isFileURL else { throw Issue.unsafe }
        let fd = open(localPath(url), O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { throw Issue.unsafe }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
            throw Issue.unsafe
        }
        guard info.st_size <= limit else { throw Issue.tooLarge(limit) }
        var data = Data()
        while let chunk = try file.read(upToCount: min(65536, limit + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= limit else { throw Issue.tooLarge(limit) }
        }
        guard !data.contains(0), let text = String(data: data, encoding: .utf8) else { throw Issue.encoding }
        return text
    }
}
