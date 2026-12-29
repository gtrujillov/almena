//
//  PromptStore.swift
//  Almena
//
//  Created by Gonzalo Trujillo Vallejo on 29/12/2026.
//

import Foundation
import Darwin

struct Prompt: Identifiable, Hashable, Sendable {
    let file: URL
    var id: String { file.path }
    var name: String { file.deletingPathExtension().lastPathComponent }
}

protocol PromptStore: Sendable {
    func list(in directory: URL) throws -> [Prompt]
    func text(for prompt: Prompt) throws -> String
}

struct FolderPromptStore: PromptStore {
    enum Issue: LocalizedError {
        case controlCharacters
        var errorDescription: String? { L("The prompt contains control characters that cannot be sent safely.") }
    }

    private let extensions: Set<String> = ["txt", "md"]
    private let maxBytes = 256 * 1024

    func list(in directory: URL) throws -> [Prompt] {
        guard directory.isFileURL else { throw LocalTextFile.Issue.unsafe }
        let fd = open(LocalTextFile.localPath(directory), O_DIRECTORY | O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY)
        if fd < 0 && errno == ENOENT { return [] }
        guard fd >= 0 else { throw LocalTextFile.Issue.unsafe }
        guard let stream = fdopendir(fd) else {
            close(fd)
            throw LocalTextFile.Issue.unsafe
        }
        defer { closedir(stream) }
        var results: [Prompt] = []
        while let entry = readdir(stream) {
            try Task.checkCancellation()
            let name = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            guard !name.hasPrefix("."), !name.contains("\u{fffd}"),
                  name.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
                  extensions.contains((name as NSString).pathExtension.lowercased()) else { continue }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, info.st_size <= maxBytes else { continue }
            results.append(Prompt(file: directory.appendingPathComponent(name)))
        }
        return results.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    func text(for prompt: Prompt) throws -> String {
        guard extensions.contains(prompt.file.pathExtension.lowercased()) else { throw LocalTextFile.Issue.unsafe }
        let text = try LocalTextFile.read(prompt.file, limit: maxBytes)
        guard text.unicodeScalars.allSatisfy({ scalar in
            switch scalar.value {
            case 9, 10, 13: return true
            case 0...31, 127...159, 0x202a...0x202e, 0x2066...0x2069: return false
            default: return true
            }
        }) else { throw Issue.controlCharacters }
        return text
    }
}
