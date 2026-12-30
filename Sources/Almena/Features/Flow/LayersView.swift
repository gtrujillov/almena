import SwiftUI

/// The scheme of the project with the pieces that the change touches lit: at a glance, where you are.
struct LayersView: View {
    let chart: FlowChart
    /// The piece of the function that you are looking at.
    let here: Architecture.Place?
    let palette: Palette
    let choose: (Architecture.Pattern?, Architecture.Seat) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(chart.layers) { layer in
                    HStack(spacing: 6) {
                        Text(verbatim: layer.pattern?.name ?? (chart.layers.count == 1 ? L("Parts") : L("Other parts"))).fontWeight(.semibold).foregroundStyle(.secondary).padding(.trailing, 2)
                        ForEach(layer.pieces) { piece in item(layer.pattern, piece) }
                    }
                }
                if !chart.unknown.isEmpty {
                    Text(L("Part not known: {0}", String(chart.unknown.count))).foregroundStyle(.secondary)
                        .help(L("Neither its name, its type nor its folder tells which part it is.") + "\n\n" + chart.unknown.prefix(20).joined(separator: "\n"))
                }
            }.font(.callout).lineLimit(1).fixedSize().padding(.horizontal, 22).padding(.vertical, 6)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .accessibilityElement(children: .contain).accessibilityLabel(L("Parts of the project that change"))
    }

    private func item(_ pattern: Architecture.Pattern?, _ piece: Architecture.Layer.Piece) -> some View {
        let count = piece.files.count, touched = count > 0
        let current = here.map { $0.pattern == pattern && ($0.seat ?? Architecture.Seat("", $0.part)) == piece.seat } ?? false
        return Button { choose(pattern, piece.seat) } label: {
            HStack(spacing: 5) {
                if !piece.seat.letter.isEmpty { Text(verbatim: piece.seat.letter).fontWeight(.bold).foregroundStyle(touched ? palette.signal : .secondary) }
                Text(verbatim: piece.seat.part.name).foregroundStyle(touched ? AnyShapeStyle(palette.text) : AnyShapeStyle(.secondary))
                if count > 1 { Text(verbatim: String(count)).monospacedDigit().foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(current ? palette.tint.opacity(0.2) : palette.sidebar, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(touched ? palette.signal : Color.secondary.opacity(0.3), lineWidth: touched ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).allowsHitTesting(touched)
        .help(([piece.seat.part.purpose, touched ? L("Changed files: {0}", String(count)) : L("Without changes")] + piece.files.prefix(20)).joined(separator: "\n"))
        .accessibilityLabel([piece.seat.letter, piece.seat.part.name].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(touched ? L("Changed files: {0}", String(count)) : L("Without changes"))
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

extension Architecture.Part {
    /// What it is for, in one sentence.
    var purpose: String {
        switch self {
        case .view: L("What is seen on the screen and touched.")
        case .viewController: L("Controls one screen.")
        case .viewModel: L("Keeps the state of the view and prepares what it shows.")
        case .presenter: L("Decides what the view shows.")
        case .interactor: L("Does the work of the screen: its rules and its data.")
        case .router: L("Goes from one screen to another.")
        case .coordinator: L("Decides which screen comes next.")
        case .reducer: L("Decides how the state changes with each action.")
        case .controller: L("Receives what is asked and decides the answer.")
        case .useCase: L("One thing that the program knows how to do.")
        case .repository: L("Gets and keeps the data, wherever they are.")
        case .service: L("Does one of the jobs of the program, such as a payment.")
        case .page: L("One of the pages, with the pieces that it shows.")
        case .component: L("A piece of the screen that can be used in several places.")
        case .hook: L("Gives state or behaviour to the components.")
        case .store: L("Keeps the state that many parts share.")
        case .route: L("Says which code answers each address.")
        case .middleware: L("Runs before or after each request.")
        case .handler: L("Receives a request and answers it.")
        case .job: L("Work that is done apart, without anybody waiting.")
        case .command: L("One order that the program accepts.")
        case .pipeline: L("Takes the data through several steps.")
        case .port: L("What the core asks for, without saying who does it.")
        case .adapter: L("Joins the core with something from outside.")
        case .gateway, .client: L("Talks to something outside, such as another service.")
        case .driver: L("Talks to a device or to a system.")
        case .schema: L("The shape of the data that comes in and goes out.")
        case .migration: L("Changes the shape of the database.")
        case .config: L("How the program is set up.")
        case .utility: L("Small functions that many parts use.")
        case .presentation: L("The outer layer: how the program is used.")
        case .application: L("What the program does, step by step, using the domain.")
        case .domain: L("The rules of the business, without anything from outside.")
        case .infrastructure: L("The database, the network and everything from outside.")
        case .entity, .model: L("The data and their own rules.")
        case .test: L("Checks the rest of the code.")
        }
    }
}

extension Architecture.Place {
    /// `Part VM of MVVM · ViewModel`.
    var title: String {
        guard let pattern, let seat else { return part.name }
guard !seat.letter.isEmpty else { return "\(seat.part.name) · \(pattern.name)" + (seat.part == part ? "" : " · " + part.name) }
        return L("Part {0} of {1}", seat.letter, pattern.name) + " · " + part.name
    }

    var reason: String {
        switch clue {
        case .name(let name): L("Known by its name: {0}", name)
        case .type(let name): L("Known by what it is made from: {0}", name)
        case .folder(let name): L("Known by its folder: {0}", name)
        case .drawing(let name): L("Known because it draws something on the screen: {0}", name)
        }
    }
}
