import SwiftUI

/// The welcome: one scene without cuts, over the whole window.
struct TourView: View {
    let work: Workspace
    @State var tour: Tour
    let done: () -> Void
    @AppStorage("language") private var language = ""
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var leaving = false
    @FocusState private var focused: Bool

    private let tint = Color(red: 0.62, green: 0.74, blue: 1), amber = Color(red: 1, green: 0.71, blue: 0.28)
    private let red = Color(red: 1, green: 0.47, blue: 0.47), green = Color(red: 0.45, green: 0.92, blue: 0.62)

    var body: some View {
        GeometryReader { area in
            let small = area.size.height < 640, room = area.size.width - 72
            ZStack {
                scene(area.size)
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    words(small, room).frame(maxWidth: 780).id(tour.step)
                        .transition(still ? .opacity : .asymmetric(insertion: .opacity, removal: .opacity.combined(with: .offset(y: -14))))
                    footer.padding(.top, small ? 16 : 30)
                }.padding(.horizontal, 32).padding(.bottom, small ? 14 : 24)
                if tour.step == .light || tour.step == .flow { names(area.size).transition(.opacity) }
                corners
            }
            .frame(width: area.size.width, height: area.size.height)
        }
        .background(Color(red: 0.03, green: 0.04, blue: 0.07)).foregroundStyle(.white).tint(tint)
        .environment(\.colorScheme, .dark)
        .opacity(leaving ? 0 : 1).scaleEffect(leaving && !still ? 1.12 : 1).blur(radius: leaving && !still ? 14 : 0)
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.55), value: tour.step)
        .animation(.easeInOut(duration: 0.3), value: tour.checking)
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(phases: .down, action: press)
        .onAppear { focused = true; tour.begin() }
        .onDisappear { tour.end() }
    }

    // MARK: Scene

    @ViewBuilder private func scene(_ size: CGSize) -> some View {
        if let stage = tour.stage, !still {
            TourScene(stage: stage).accessibilityHidden(true)
                .onContinuousHover { phase in
                    if case .active(let at) = phase { stage.point(place(at, size)) } else { stage.point(nil) }
                }
                .onTapGesture { stage.shock(38, at: place($0, size)); focused = true }
        } else {
            // Without a GPU or with less motion, the same story with a still image.
            VStack {
                Group {
                    switch tour.step {
                    case .failed: Image(systemName: "xmark").resizable().foregroundStyle(red)
                    case .proven: Image(systemName: "checkmark").resizable().foregroundStyle(green)
                    case .shield: Image(systemName: "checkmark.shield").resizable().foregroundStyle(tint)
                    default: AlmenaMark(color: tint, lit: [.mark, .light, .permission].contains(tour.step))
                    }
                }.scaledToFit().frame(height: size.height * 0.26).padding(.top, size.height * 0.14)
                Spacer()
            }.accessibilityHidden(true)
        }
    }

    private func place(_ at: CGPoint, _ size: CGSize) -> SIMD2<Float> {
        SIMD2(Float((at.x / size.width * 2 - 1) * size.width / size.height), Float(1 - at.y / size.height * 2))
    }

    /// Under each tower, whose it is.
    private func names(_ size: CGSize) -> some View {
        let agents = tour.step == .flow ? [("Controller", ""), ("Service", L("Changed")), ("Model", "")]
            : [("Web", L("Working")), (L("Payments"), L("Needs permission")), ("API", L("Working"))]
        return ZStack {
            ForEach(0..<3, id: \.self) { index in
                let box = TourShape.towerBox(index), fit = TourStage.fit(size)
                VStack(spacing: 2) {
                    Text(agents[index].0).fontWeight(.semibold)
                    Text(agents[index].1).font(.callout).foregroundStyle(index == 1 ? amber : .white.opacity(0.55)).opacity(agents[index].1.isEmpty ? 0 : 1)
                }
                .position(x: size.width / 2 + box.midX * fit * size.height / 2,
                          y: size.height / 2 - CGFloat(TourShape.lift) * size.height / 2 + box.maxY * fit * size.height / 2 + 24)
            }
        }.accessibilityElement(children: .combine)
    }

    // MARK: Words

    @ViewBuilder private func words(_ small: Bool, _ room: CGFloat) -> some View {
        VStack(spacing: small ? 12 : 18) {
            switch tour.step {
            case .night:
                Typed(text: L("Done. Everything works."), still: still)
                    .font(.system(size: small ? 20 : 26, design: .monospaced)).padding(.bottom, small ? 90 : 170)
            case .mark:
                title(L("AI writes the code."), L("You still understand it."), small, room)
                go(L("Start"), "↩")
            case .light:
                title(L("One light."), L("Someone needs you."), small, room)
                if !small { line(L("Work on what you want. If an agent gets stuck, you know who and why. Go there from anywhere:")) }
                key(.answerNext)
            case .permission:
                title(L("Answer without the mouse."), nil, small, room)
                terminal {
                    Text(verbatim: "Bash  npm test").foregroundStyle(amber)
                    HStack(spacing: 18) {
                        choice("y", L("Allow once"))
                        choice("n", L("Deny"))
                    }
                }
                line(L("Press Y or N. In Almena it is the same."))
            case .claim:
                title(L("It says it’s done."), L("Is it?"), small, room)
                terminal {
                    if tour.checking { Text(verbatim: "… npm test").foregroundStyle(tint) }
                    else { Text(verbatim: "● \(L("Done. All the tests pass."))") }
                }
                key(.check)
            case .failed:
                title(L("Not yet."), nil, small, room)
                terminal {
                    Text(verbatim: tour.checking ? "… npm test" : "✗ npm test").foregroundStyle(tour.checking ? tint : red)
                    Text(verbatim: "✓ npm run lint").foregroundStyle(green)
                }
                go(L("Ask the agent to fix it"), "↩")
            case .proven:
                title(L("Now there is proof."), nil, small, room)
                terminal {
                    Text(verbatim: "✓ npm test").foregroundStyle(green)
                    Text(verbatim: "✓ npm run lint").foregroundStyle(green)
                }
                line(L("2 of 2 checks. If one line of code changes, the result expires."))
                go(L("Continue"), "↩")
            case .flow:
                title(L("It works."), L("Do you know why?"), small, room)
                line(L("Almena draws who calls what has changed and which part of your project it is. That way, the project is still in your head."))
                key(.flow)
            case .shield:
                title(L("Don’t trust us. Check."), nil, small, room)
                facts(small)
                go(L("Continue"), "↩")
            case .ready: ready(small, room)
            }
        }.multilineTextAlignment(.center)
    }

    /// As big as the longest line allows, in any language.
    private func title(_ first: String, _ second: String?, _ small: Bool, _ room: CGFloat) -> some View {
        let widest = [first, second ?? ""].map { NSAttributedString(string: $0, attributes: [.font: NSFont.systemFont(ofSize: 100, weight: .semibold)]).size().width }.max() ?? 1
        let size = min(small ? 32 : 50, room / widest * 100)
        return VStack(spacing: 0) {
            Rising(text: first, delay: 0.15, still: still, gap: size * 0.23)
            if let second { Rising(text: second, delay: 0.75, still: still, gap: size * 0.23).foregroundStyle(tint) }
        }
        .font(.system(size: size, weight: .semibold)).tracking(-0.8)
        .accessibilityElement(children: .ignore).accessibilityLabel([first, second].compactMap { $0 }.joined(separator: " ")).accessibilityAddTraits(.isHeader)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.title3).foregroundStyle(.white.opacity(0.72)).frame(maxWidth: 560).fixedSize(horizontal: false, vertical: true)
            .modifier(Late(delay: 0.9, still: still))
    }

    private func terminal<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 9, content: content)
            .font(.system(size: 15, design: .monospaced)).padding(.horizontal, 20).padding(.vertical, 14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.13)))
            .modifier(Late(delay: 0.5, still: still))
    }

    private func choice(_ name: String, _ text: String) -> some View {
        Button { tour.next() } label: {
            HStack(spacing: 8) {
                Text(name).fontWeight(.semibold).foregroundStyle(.black).padding(.horizontal, 6).background(amber)
                Text(text)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func go(_ text: String, _ hint: String) -> some View {
        Button { tour.next() } label: {
            HStack(spacing: 10) { Text(text).fontWeight(.semibold); Text(hint).opacity(0.6).accessibilityHidden(true) }
                .font(.title3).foregroundStyle(.black).padding(.horizontal, 24).frame(height: 44)
                .background(.white, in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(Pressed()).keyboardShortcut(.defaultAction).disabled(tour.checking).opacity(tour.checking ? 0.5 : 1)
        .modifier(Late(delay: 1.1, still: still))
    }

    /// The real key, also if the user has changed it.
    private func key(_ command: Command) -> some View {
        Button { tour.next() } label: {
            Keycaps(keys: ShortcutStore.shared[command].label, color: command == .answerNext ? amber : tint, still: still)
        }
        .buttonStyle(Pressed()).shortcut(command).disabled(tour.checking).opacity(tour.checking ? 0.5 : 1)
        .accessibilityLabel(command.title)
        .modifier(Late(delay: 1.1, still: still))
    }

    private func facts(_ small: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            ForEach(Array(tour.facts.enumerated()), id: \.element.id) { index, fact in
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: fact.state == .proven ? "checkmark.seal.fill" : fact.state == .broken ? "exclamationmark.triangle.fill" : "lock.fill")
                        .font(.title3).foregroundStyle(fact.state == .proven ? green : fact.state == .broken ? red : tint).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(fact.title).fontWeight(.semibold)
                        if !small { Text(fact.detail).font(.callout).foregroundStyle(.white.opacity(0.68)).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading).padding(13).frame(maxHeight: .infinity, alignment: .top)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.11)))
                .help(fact.detail).accessibilityElement(children: .combine)
                .modifier(Late(delay: 0.5 + Double(index) * 0.16, still: still))
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func ready(_ small: Bool, _ room: CGFloat) -> some View {
        VStack(spacing: small ? 14 : 22) {
            title(L("Your Mac is ready."), nil, small, room)
            if work.agents.agents.isEmpty {
                line("\(L("No agents found yet")). \(L("Install one, or add it in Settings → Agents."))")
            } else {
                HStack(spacing: 10) {
                    ForEach(Array(work.agents.agents.prefix(5).enumerated()), id: \.element.id) { index, agent in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(green).accessibilityHidden(true)
                            Text(agent.name).fontWeight(.medium)
                        }
                        .padding(.horizontal, 15).frame(height: 38).background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.14)))
                        .modifier(Late(delay: 0.6 + Double(index) * 0.14, still: still))
                    }
                }
                line(L("We have found your agents. They work with your own account."))
            }
            HStack(spacing: 14) {
                Button { leave { work.chooseFolder() } } label: {
                    HStack(spacing: 10) { Text(L("Open a project…")).fontWeight(.semibold); Text(verbatim: "↩").opacity(0.6).accessibilityHidden(true) }
                        .font(.title3).foregroundStyle(.black).padding(.horizontal, 24).frame(height: 44).background(.white, in: Capsule())
                }.buttonStyle(Pressed()).keyboardShortcut(.defaultAction)
                Button { leave {} } label: {
                    Text(L("Explore on my own")).font(.title3).padding(.horizontal, 20).frame(height: 44)
                        .background(.white.opacity(0.13), in: Capsule())
                }.buttonStyle(Pressed())
            }.modifier(Late(delay: 1.2, still: still))
        }.padding(.bottom, small ? 40 : 150)
    }

    // MARK: Frame

    private var footer: some View {
        HStack(spacing: 8) {
            ForEach(0..<Tour.Step.chapters, id: \.self) { index in
                Capsule().fill(.white.opacity(index == tour.step.chapter ? 0.9 : 0.22)).frame(width: index == tour.step.chapter ? 22 : 7, height: 7)
            }
        }
        .animation(still ? nil : .spring(duration: 0.45), value: tour.step)
        .accessibilityElement().accessibilityLabel(L("{0} of {1}", String(tour.step.chapter + 1), String(Tour.Step.chapters)))
    }

    private var corners: some View {
        VStack {
            HStack(spacing: 14) {
                Spacer()
                LanguagePicker(choice: $language).labelsHidden().fixedSize()
                Button { tour.sound.muted.toggle() } label: {
                    Image(systemName: tour.sound.muted ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 28, height: 28).contentShape(Rectangle())
                }.accessibilityLabel(tour.sound.muted ? L("Turn on the sound") : L("Turn off the sound")).help(tour.sound.muted ? L("Turn on the sound") : L("Turn off the sound"))
                if tour.step != .ready {
                    Button { leave {} } label: { Text("\(L("Skip"))  esc").padding(.vertical, 6).contentShape(Rectangle()) }
                }
            }
            .buttonStyle(.plain).foregroundStyle(.white.opacity(0.65)).padding(.horizontal, 20).padding(.top, 12)
            Spacer()
        }
    }

    // MARK: Keys

    private func press(_ key: KeyPress) -> KeyPress.Result {
        if key.key == .escape { leave {}; return .handled }
        if key.key == .leftArrow { tour.back(); return .handled }
        if key.key == .space, tour.step.teaches == nil, tour.step != .permission, tour.step != .ready { tour.next(); return .handled }
        if tour.step == .permission, ["y", "n"].contains(key.characters.lowercased()) { tour.next(); return .handled }
        return .ignored
    }

    private func leave(_ action: @escaping () -> Void) {
        guard !leaving else { return }
        withAnimation(.easeIn(duration: still ? 0.2 : 0.5)) { leaving = true }
        tour.end()
        DispatchQueue.main.asyncAfter(deadline: .now() + (still ? 0.2 : 0.5)) { done(); action() }
    }
}

// MARK: Pieces

/// Each word comes out of the mist.
private struct Rising: View {
    let text: String
    let delay: Double
    let still: Bool
    let gap: CGFloat
    @State private var shown = false

    var body: some View {
        let words = text.split(separator: " ").map(String.init)
        HStack(spacing: gap) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                Text(word)
                    .opacity(shown ? 1 : 0).blur(radius: shown || still ? 0 : 12).offset(y: shown || still ? 0 : 18)
                    .animation(.spring(duration: 0.8).delay(still ? 0 : delay + Double(index) * 0.09), value: shown)
            }
        }.fixedSize(horizontal: false, vertical: true).lineLimit(1).onAppear { shown = true }
    }
}

private struct Late: ViewModifier {
    let delay: Double
    let still: Bool
    @State private var shown = false
    func body(content: Content) -> some View {
        content.opacity(shown ? 1 : 0).offset(y: shown || still ? 0 : 10)
            .onAppear { withAnimation(.easeOut(duration: 0.5).delay(still ? 0 : delay)) { shown = true } }
    }
}

private struct Typed: View {
    let text: String
    let still: Bool
    @State private var start = Date.now

    var body: some View {
        TimelineView(.periodic(from: start, by: 0.045)) { context in
            let passed = context.date.timeIntervalSince(start)
            let count = still ? text.count : max(0, Int((passed - 0.35) / 0.045))
            HStack(spacing: 0) {
                Text(verbatim: "● ").opacity(count > 0 ? 0.55 : 0)
                Text(verbatim: String(text.prefix(count)))
                Rectangle().fill(.white.opacity(Int(passed * 2) % 2 == 0 || count < text.count ? 0.9 : 0)).frame(width: 12, height: 24)
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel(text)
    }
}

/// Big keys that ask to be pressed.
private struct Keycaps: View {
    let keys: String
    let color: Color
    let still: Bool
    @State private var breathing = false

    var body: some View {
        HStack(spacing: 9) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(String(key)).font(.system(size: 26, weight: .medium, design: .rounded))
                    .frame(width: 58, height: 58)
                    .background(LinearGradient(colors: [.white.opacity(0.20), .white.opacity(0.07)], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(color.opacity(breathing ? 0.95 : 0.35), lineWidth: 1.5))
                    .shadow(color: color.opacity(breathing ? 0.55 : 0.08), radius: breathing ? 18 : 6)
            }
        }
        .contentShape(Rectangle())
        .onAppear { if !still { withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { breathing = true } } else { breathing = true } }
    }
}

private struct Pressed: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
