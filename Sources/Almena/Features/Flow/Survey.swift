import CodeFacts
import Foundation

/// Every part of the project, with its functions as they are now. It is only read when you ask for it.
struct Survey: Equatable, Sendable {
    struct Function: Equatable, Sendable, Identifiable {
        let id: String, title: String, path: String, line: Int, end: Int, print: String
    }

    var layers: [Architecture.Layer] = []
    /// Files whose part is not known.
    var unknown: [String] = []
    var functions: [String: Function] = [:]

    init() {}

    init(_ facts: [FileFacts], paths: some Sequence<String>) {
        let architecture = Architecture(paths: paths, facts: facts), graph = CodeGraph(facts)
        let files = Set(paths).filter { Architecture.reads($0) && !Attention.isTest($0) && architecture.place($0)?.part != .test }
        layers = architecture.layers(Array(files))
        unknown = files.filter { architecture.place($0) == nil }.sorted()
        for (id, place) in graph.places where !place.symbol.test && files.contains(place.path) {
            functions[id] = Function(id: id, title: FlowChart.title(place, view: FlowChart.draws(place, in: graph)), path: place.path,
                                     line: place.symbol.line, end: place.symbol.end, print: place.symbol.print)
        }
    }
}
