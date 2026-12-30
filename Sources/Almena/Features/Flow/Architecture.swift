import CodeFacts
import Foundation

/// Which part of the project each file is: the view, its view model, an interactor… It comes from how the project names things,
/// what each type is made from and its folders. What does not tell stays without a part: a wrong answer is worse than none.
struct Architecture: Equatable, Sendable {
    enum Part: String, CaseIterable, Sendable {
        case view, page, component, viewController, viewModel, presenter, interactor, router, coordinator, reducer, hook, store
        case route, middleware, handler, controller, useCase, service, job, command, pipeline, port, adapter, gateway, client, driver, repository, schema, entity, model, migration, config, utility
        case presentation, application, domain, infrastructure
        case test

        /// As people write it in code, in any language.
        var name: String {
            switch self {
            case .route: "Routes"
            case .utility: "Utils"
            case .test: "Tests"
            default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
            }
        }
    }

    enum Pattern: String, Sendable {
        case viper = "VIPER", mvvm = "MVVM", mvvmc = "MVVM-C", mvp = "MVP", tca = "TCA", mvc = "MVC", hexagonal = "Hexagonal", layered = "Layers", clean = "Clean"

        /// Only one of them has words that are not a name.
        var name: String { self == .layered ? L("Layers") : rawValue }

        /// The pieces, in the order of its letters.
        var seats: [Seat] {
            switch self {
            case .viper: [Seat("V", .view), Seat("I", .interactor), Seat("P", .presenter), Seat("E", .entity), Seat("R", .router)]
            case .mvvm: [Seat("M", .model), Seat("V", .view), Seat("VM", .viewModel)]
            case .mvvmc: [Seat("M", .model), Seat("V", .view), Seat("VM", .viewModel), Seat("C", .coordinator)]
            case .mvp: [Seat("M", .model), Seat("V", .view), Seat("P", .presenter)]
            case .tca: [Seat("", .view), Seat("", .reducer)]
            case .mvc: [Seat("M", .model), Seat("V", .view), Seat("C", .controller)]
            case .layered: [Seat("", .controller), Seat("", .service), Seat("", .repository), Seat("", .model)]
            case .hexagonal: [Seat("", .domain), Seat("", .useCase), Seat("", .port), Seat("", .adapter)]
            case .clean: [Seat("", .presentation), Seat("", .application), Seat("", .domain), Seat("", .infrastructure)]
            }
        }

        /// The screen of UIKit is the view in every pattern but MVC, and VIPER calls its models entities.
        func seat(of part: Part) -> Seat? {
            let part: Part = switch part {
            case .viewController: self == .mvc ? .controller : .view
            case .page, .component: self == .layered || self == .hexagonal ? part : .view
            case .handler, .route: self == .layered ? .controller : part
            case .entity, .model: self == .viper ? .entity : self == .hexagonal ? .domain : .model
            default: part
            }
            return seats.first { $0.part == part }
        }
    }

    struct Seat: Hashable, Sendable {
        let letter: String, part: Part
        init(_ letter: String, _ part: Part) { self.letter = letter; self.part = part }
    }

    /// What gave it away.
    enum Clue: Hashable, Sendable { case name(String), type(String), folder(String), drawing(String) }

    struct Place: Hashable, Sendable {
        let part: Part
        var pattern: Pattern?
        let clue: Clue
        /// The layer of its folder, when the project is divided in them.
        var ring: Part?
        var seat: Seat? { pattern == .clean ? ring.map { Seat("", $0) } : pattern?.seat(of: part) }
        /// `VM · MVVM`, or only its name when the pattern does not have letters.
        var label: String {
            guard let pattern, let seat, !seat.letter.isEmpty else { return part.name }
            return "\(seat.letter) · \(pattern.name)"
        }
    }

    /// A pattern, or what is outside of any, with the files of the change in each piece.
    struct Layer: Equatable, Sendable, Identifiable {
        struct Piece: Equatable, Sendable, Identifiable {
            let seat: Seat
            var files: [String]
            var id: Seat { seat }
        }
        let pattern: Pattern?
        var pieces: [Piece]
        var id: String { pattern?.rawValue ?? "" }
    }

    private var files: [String: Place] = [:]
    private var types: [String: Place] = [:]
    private var folders: [String: Set<Part>] = [:]
    private var composable = false
    private var all: Set<Part> = []
    private var presenters = 0

    init() {}

    /// The folders that contain the layers of a clean architecture.
    private var centers: Set<String> = []

    init(paths: some Sequence<String>, facts: [FileFacts] = []) {
        var rings: [String: Set<Part>] = [:], seen = Set<String>()
        for path in paths {
            for folder in Self.folders(of: path) where !folder.isEmpty && seen.insert(folder).inserted {
                if let ring = Self.ring((folder as NSString).lastPathComponent) { rings[(folder as NSString).deletingLastPathComponent, default: []].insert(ring) }
            }
        }
        centers = Set(rings.filter { $0.value.isSuperset(of: [.domain, .application, .infrastructure]) }.keys)
        let known = Dictionary(facts.map { ($0.path, $0) }) { _, last in last }
        for path in Set(paths) {
            let declared = known[path]?.symbols.filter { $0.kind == .type } ?? []
            composable = composable || declared.contains { $0.inherits.contains("Reducer") }
            for type in declared { if let place = Self.read(type: type) { types[path + "\n" + type.name] = place } }
            let drawn = known[path]?.symbols.first { $0.view && $0.container.isEmpty }
            let found = Self.read(path, declared, drawn), ring = found?.part == .test ? nil : ring(of: path)
            guard var place = found ?? ring.map({ Place(part: $0.part, clue: .folder($0.folder)) }) else { continue }
            place.ring = ring?.part
            files[path] = place
            guard place.part != .test else { continue }
            all.insert(place.part)
            if place.part == .presenter { presenters += 1 }
            for folder in Self.folders(of: path) { folders[folder, default: []].insert(place.part) }
        }
        for (path, place) in files {
            let pattern = place.ring != nil ? .clean : pattern(of: place.part, at: path)
            files[path]?.pattern = pattern
        }
        for (key, place) in types {
            let path = String(key.prefix { $0 != "\n" }), ring = files[path]?.ring
            let pattern = ring != nil ? .clean : pattern(of: place.part, at: path)
            types[key]?.ring = ring
            types[key]?.pattern = pattern
        }
    }

    func place(_ path: String) -> Place? { files[path] }
    static func reads(_ path: String) -> Bool { code.contains((path as NSString).pathExtension.lowercased()) }

    /// A file can have a view and its view model: the type knows better.
    func place(_ path: String, type: String) -> Place? {
        guard let file = files[path] else { return types[path + "\n" + type] }
        return file.part == .test ? file : types[path + "\n" + type] ?? file
    }

    /// Where the change falls. The pieces without changes are also there, so the whole scheme can be seen.
    func layers(_ changed: [String]) -> [Layer] {
        var result: [Layer] = [], loose: [Part: [String]] = [:]
        for path in changed.sorted() {
            guard let place = files[path] else { continue }
            guard let pattern = place.pattern, let seat = place.seat else { loose[place.part, default: []].append(path); continue }
            if !result.contains(where: { $0.pattern == pattern }) { result.append(Layer(pattern: pattern, pieces: pattern.seats.map { .init(seat: $0, files: []) })) }
            let layer = result.firstIndex { $0.pattern == pattern }!, piece = result[layer].pieces.firstIndex { $0.seat == seat }!
            result[layer].pieces[piece].files.append(path)
        }
        result.sort { ($1.pieces.map(\.files.count).reduce(0, +), $0.id) < ($0.pieces.map(\.files.count).reduce(0, +), $1.id) }
        let rest = Part.allCases.compactMap { part in loose[part].map { Layer.Piece(seat: Seat("", part), files: $0) } }
        return rest.isEmpty ? result : result + [Layer(pattern: nil, pieces: rest)]
    }

    // MARK: The pattern

    private func ring(of path: String) -> (part: Part, folder: String)? {
        guard !centers.isEmpty else { return nil }
        for folder in Self.folders(of: path) where !folder.isEmpty && centers.contains((folder as NSString).deletingLastPathComponent) {
            let name = (folder as NSString).lastPathComponent
            return Self.ring(name).map { ($0, name) }
        }
        return nil
    }

    /// `Domain` and `Shop.Domain` are the same.
    private static func ring(_ folder: String) -> Part? {
        switch words(folder).last {
        case "domain", "core": .domain
        case "application": .application
        case "infrastructure", "infra": .infrastructure
        case "presentation", "web", "api", "ui": .presentation
        default: nil
        }
    }

    /// The nearest folder that has the pieces decides, so an old module in VIPER can live next to a new one in MVVM.
    private func pattern(of part: Part, at path: String) -> Pattern? {
        guard part != .test else { return nil }
        for folder in Self.folders(of: path) {
            let found = patterns(folders[folder] ?? []).filter { $0.seat(of: part) != nil }
            // Two at once: the names do not tell which one it belongs to.
            if !found.isEmpty { return found.count == 1 ? found[0] : nil }
        }
        return nil
    }

    private func patterns(_ parts: Set<Part>) -> [Pattern] {
        var found: [Pattern] = []
        let screen = !parts.isDisjoint(with: [.view, .viewController, .page, .component]), data = parts.contains(.model) || parts.contains(.entity)
        if parts.isSuperset(of: [.presenter, .interactor, .router]) { found.append(.viper) }
        if parts.contains(.viewModel), screen || data { found.append(all.contains(.coordinator) ? .mvvmc : .mvvm) }
        if parts.contains(.presenter), !parts.contains(.interactor), screen, presenters > 1 { found.append(.mvp) }
        if composable, parts.contains(.reducer), screen { found.append(.tca) }
        if all.isDisjoint(with: [.viewModel, .presenter, .reducer]), data, parts.contains(.viewController) || parts.contains(.controller) && parts.contains(.view) { found.append(.mvc) }
        if parts.isSuperset(of: [.port, .adapter]) { found.append(.hexagonal) }
        // With a repository, the layers say more than the letters.
        else if all.isDisjoint(with: [.viewModel, .presenter, .reducer, .viewController]), parts.isSuperset(of: [.service, .repository]), !parts.isDisjoint(with: [.controller, .handler, .route]) {
            found.removeAll { $0 == .mvc }
            found.append(.layered)
        }
        return found
    }

    /// From the nearest one to the root, which is empty.
    private static func folders(of path: String) -> [String] {
        var parts = path.split(separator: "/").dropLast(), result: [String] = []
        while !parts.isEmpty { result.append(parts.joined(separator: "/")); parts = parts.dropLast() }
        return result + [""]
    }

    // MARK: The clues

    /// What a type is made from, in the usual libraries of each place.
    private static let parents: [String: Part] = {
        var result: [String: Part] = [:]
        for (part, names) in [
            (Part.view, ["View", "ViewModifier", "NSViewRepresentable", "UIViewRepresentable", "UIViewControllerRepresentable", "UIView", "NSView", "UITableViewCell", "UICollectionViewCell", "Activity", "AppCompatActivity", "ComponentActivity", "Fragment"]),
            (.viewController, ["UIViewController", "NSViewController", "UITableViewController", "UICollectionViewController", "UITabBarController", "UINavigationController"]),
            (.component, ["Component", "PureComponent", "LitElement", "HTMLElement"]), (.viewModel, ["ViewModel", "AndroidViewModel"]), (.reducer, ["Reducer"]),
            (.controller, ["ApplicationController", "ControllerBase", "Controller"]), (.repository, ["JpaRepository", "CrudRepository", "DbContext"]),
            (.model, ["ApplicationRecord", "Model"]), (.schema, ["BaseModel", "FormRequest", "JsonResource"]), (.job, ["ApplicationJob", "ShouldQueue"]), (.migration, ["Migration"]), (.command, ["BaseCommand"])
        ] { for name in names { result[name] = part } }
        return result
    }()
    private static let code: Set = ["swift", "m", "mm", "h", "kt", "java", "ts", "tsx", "js", "jsx", "mjs", "cjs", "vue", "svelte", "astro", "dart", "py", "rb", "php", "cs", "go", "rs", "c", "cc", "cpp", "cxx", "hpp", "hh", "scala", "ex", "exs", "xib", "storyboard"]
    /// They only draw, whatever their folder is.
    private static let templates: Set = ["erb", "haml", "slim", "cshtml", "razor", "twig", "ejs", "hbs", "jsp"]
    private static let script: Set = ["ts", "tsx", "js", "jsx", "mjs", "cjs"]
    /// They say what kind of declaration it is, not which part.
    private static let endings: Set = ["protocol", "protocols", "interface", "type", "input", "output", "impl", "implementation", "extension", "extensions", "base", "abstract"]

    private static func read(_ path: String, _ types: [FileFacts.Symbol], _ drawn: FileFacts.Symbol?) -> Place? {
        let file = (path as NSString).lastPathComponent, kind = (file as NSString).pathExtension.lowercased()
        if templates.contains(kind) || kind == "html" && folders(of: path).contains(where: { ["templates", "views"].contains(($0 as NSString).lastPathComponent) }) { return Place(part: .view, clue: .name(file)) }
        guard code.contains(kind) else { return nil }
        let stem = String((file as NSString).deletingPathExtension.prefix { $0 != "+" })
        if Attention.isTest(path) { return Place(part: .test, clue: .name(stem)) }
        // In Django, a view is who answers.
        if kind == "py", stem == "views" || (path as NSString).deletingLastPathComponent.hasSuffix("/views") { return Place(part: .handler, clue: .name(stem)) }
        // `useCart` is a hook of React.
        let words = words(stem)
        if script.contains(kind), words.count > 1, words[0] == "use", stem.hasPrefix("use"), words[1] != "case" { return Place(part: .hook, clue: .name(stem)) }
        if let part = part(named: stem) ?? (words.count == 1 ? part(folder: stem) : nil) { return Place(part: part, clue: .name(stem)) }
        // The type with the name of the file speaks for it. If not, all of them must agree.
        if let main = types.first(where: { $0.name == stem }).flatMap(read(type:)) { return main }
        let places = types.compactMap(read(type:))
        if let first = places.first, places.allSatisfy({ $0.part == first.part }) { return first }
        if ["xib", "storyboard"].contains(kind) { return Place(part: .view, clue: .name(file)) }
        for folder in path.split(separator: "/").dropLast().reversed() { if let part = part(folder: String(folder)) { return Place(part: part, clue: .folder(String(folder))) } }
        if ["vue", "svelte", "astro"].contains(kind) { return Place(part: .component, clue: .name(file)) }
        if let drawn { return Place(part: script.contains(kind) ? .component : .view, clue: .drawing(drawn.name)) }
        return nil
    }

    private static func read(type: FileFacts.Symbol) -> Place? {
        if let part = part(named: type.name) { return Place(part: part, clue: .name(type.name)) }
        for parent in type.inherits { if let part = parents[parent] { return Place(part: part, clue: .type(parent)) } }
        return nil
    }

    /// `CartViewModel`, `cart-view-model` and `cart_view_model` are the same. `Review` is not a view.
    static func words(_ name: String) -> [String] {
        var words: [String] = [], last: Character?
        let letters = Array(name)
        for (index, letter) in letters.enumerated() {
            guard letter.isLetter || letter.isNumber else { last = nil; continue }
            let next = letters.indices.contains(index + 1) ? letters[index + 1] : nil
            if let last, !(letter.isUppercase && (!last.isUppercase || next?.isLowercase == true)) { words[words.count - 1].append(letter) } else { words.append(String(letter)) }
            last = letter
        }
        return words.map { $0.lowercased() }
    }

    private static func part(named name: String) -> Part? {
        var words = words(name)
        while words.count > 1, endings.contains(words.last!) { words.removeLast() }
        guard let last = words.last else { return nil }
        let two = words.suffix(2).joined()
        switch two {
        case "viewmodel": return .viewModel
        case "viewcontroller": return .viewController
        case "usecase": return .useCase
        default: break
        }
        switch last {
        case "viewmodel", "vm": return .viewModel
        case "viewcontroller", "vc": return .viewController
        case "usecase": return .useCase
        case "view", "screen", "cell": return .view
        case "presenter": return .presenter
        case "interactor": return .interactor
        case "router", "wireframe": return .router
        case "coordinator": return .coordinator
        case "reducer": return .reducer
        case "controller": return .controller
        case "repository": return .repository
        case "service": return .service
        case "entity": return .entity
        case "model": return .model
        case "page": return .page
        case "component": return .component
        case "store", "slice": return .store
        case "middleware": return .middleware
        case "handler", "endpoint", "resolver": return .handler
        case "routes", "urls": return .route
        case "schema", "dto", "serializer": return .schema
        case "dao": return .repository
        case "port": return .port
        case "adapter": return .adapter
        case "gateway": return .gateway
        case "client": return .client
        case "driver": return .driver
        case "job", "worker", "consumer": return .job
        case "command": return .command
        case "pipeline", "dag": return .pipeline
        case "migration": return .migration
        case "config", "configuration", "settings": return .config
        case "utils", "util", "utilities", "helper", "helpers": return .utility
        default: return nil
        }
    }

    private static func part(folder name: String) -> Part? {
        switch words(name).joined() {
        case "view", "views", "screens": return .view
        case "pages": return .page
        case "components": return .component
        case "hooks", "composables": return .hook
        case "store", "stores", "slices": return .store
        case "routes": return .route
        case "handler", "handlers", "endpoints", "resolvers": return .handler
        case "middleware", "middlewares": return .middleware
        case "schema", "schemas", "dto", "dtos", "serializers": return .schema
        case "migration", "migrations", "migrate": return .migration
        case "port", "ports": return .port
        case "adapter", "adapters": return .adapter
        case "gateways": return .gateway
        case "clients": return .client
        case "drivers": return .driver
        case "jobs", "workers", "consumers": return .job
        case "cmd", "commands", "cli": return .command
        case "pipeline", "pipelines", "dags": return .pipeline
        case "config", "settings": return .config
        case "utils", "util", "helpers", "utilities": return .utility
        case "viewmodel", "viewmodels": return .viewModel
        case "viewcontrollers": return .viewController
        case "presenter", "presenters": return .presenter
        case "interactor", "interactors": return .interactor
        case "router", "routers", "wireframe", "wireframes": return .router
        case "coordinators": return .coordinator
        case "reducers": return .reducer
        case "controllers": return .controller
        case "usecases": return .useCase
        case "repository", "repositories", "dao": return .repository
        case "service", "services": return .service
        case "entity", "entities": return .entity
        case "model", "models": return .model
        default: return nil
        }
    }
}
