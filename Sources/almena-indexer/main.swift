import CodeFacts
import Darwin
import Foundation

// Reads an order from the input and answers with one line for each file. It opens files of the project and nothing else.
let input = FileHandle.standardInput.readDataToEndOfFile()
guard let order = try? JSONDecoder().decode(IndexOrder.self, from: input) else { exit(2) }

let output = NSLock()

@Sendable func answer(_ path: String) {
    let facts = SourceReader.read(path, in: order.root, text: order.texts[path])
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    guard var line = try? encoder.encode(facts) else { return }
    line.append(10)
    output.withLock { FileHandle.standardOutput.write(line) }
}

if order.inOrder { order.files.forEach(answer) }
else { DispatchQueue.concurrentPerform(iterations: order.files.count) { answer(order.files[$0]) } }
