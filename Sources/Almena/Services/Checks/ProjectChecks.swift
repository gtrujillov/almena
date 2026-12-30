import Foundation

/// Checks that a project already declares in its own files. They are only offered.
enum ProjectChecks {
    static func find(in folder: URL) -> [String] {
        func has(_ name: String) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) }
        func text(_ name: String) -> String { (try? LocalTextFile.read(folder.appendingPathComponent(name), limit: 512 * 1024)) ?? "" }
        var found: [String] = []
        if has("Package.swift") { found.append("swift test") }
        if has("package.json"),
           let body = try? JSONSerialization.jsonObject(with: Data(text("package.json").utf8)) as? [String: Any],
           let scripts = body["scripts"] as? [String: Any] {
            let tool = has("pnpm-lock.yaml") ? "pnpm" : has("yarn.lock") ? "yarn" : has("bun.lock") || has("bun.lockb") ? "bun" : "npm"
            // `npm init` writes a test that always fails.
            if let test = scripts["test"] as? String, !test.contains("no test specified") {
                found.append(tool == "bun" ? "bun run test" : "\(tool) test")
            }
            for name in ["lint", "typecheck"] where scripts[name] != nil { found.append("\(tool) run \(name)") }
        }
        if has("Cargo.toml") { found.append("cargo test") }
        if has("go.mod") { found.append("go test ./...") }
        if has("pytest.ini") || has("conftest.py") || text("pyproject.toml").contains("pytest") { found.append("pytest") }
        if text("Makefile").contains(#/(?m)^test:/#) { found.append("make test") }
        if has("gradlew") { found.append("./gradlew test") }
        return Array(found.prefix(4))
    }
}
