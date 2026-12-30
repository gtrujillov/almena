import AppKit
import MetalKit
import SwiftUI
import Testing
@testable import Almena

@Test func everyShapeHasAPlaceForEachGrain() {
    for shape in [TourShape.dust, .mark(lit: true), .mark(lit: false), .towers(lit: 1), .towers(lit: nil), .cross, .check, .shield, .wall] {
        let goals = shape.goals(4_000)
        #expect(goals.count == 4_000 && goals.allSatisfy { $0.x.isFinite && abs($0.x) <= 2.1 && abs($0.y) <= 1.5 })
        #expect(goals.contains { $0.w == 0 } == (shape != .dust))
        #expect(goals.contains { $0.w == 1 } == [.mark(lit: true), .towers(lit: 1)].contains(shape))
        #expect(goals == shape.goals(4_000))
    }
}

/// Looks at the scene without a window. Macs without a GPU do not have it.
@MainActor func photograph(_ stage: TourStage, _ size: CGSize, after seconds: Double, to file: URL?) throws -> (gpu: Double, lit: Int) {
    let plan = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: Int(size.width), height: Int(size.height), mipmapped: false)
    plan.usage = [.renderTarget, .shaderRead]
    plan.storageMode = .shared
    let texture = try #require(stage.device.makeTexture(descriptor: plan))
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = texture
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].storeAction = .store
    var gpu: [Double] = []
    for _ in 0..<Int(seconds * 60) {
        let commands = try #require(stage.render(pass, size: size, seconds: 1 / 60))
        commands.waitUntilCompleted()
        #expect(commands.error == nil)
        gpu.append(commands.gpuEndTime - commands.gpuStartTime)
    }
    var pixels = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
    texture.getBytes(&pixels, bytesPerRow: texture.width * 4, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
    if let file {
        let data = NSMutableData(bytes: pixels, length: pixels.count)
        let provider = try #require(CGDataProvider(data: data))
        let image = try #require(CGImage(width: texture.width, height: texture.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: texture.width * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: [.byteOrder32Little, CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue)],
                                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: file)
    }
    return (gpu.sorted()[gpu.count / 2], stride(from: 1, to: pixels.count, by: 4).reduce(0) { $0 + (pixels[$1] > 60 ? 1 : 0) })
}

@MainActor @Test func theSceneBuildsTheMarkOnTheGPU() throws {
    guard let stage = TourStage(format: .bgra8Unorm_srgb, count: 8_000) else { return }
    let before = try photograph(stage, CGSize(width: 320, height: 200), after: 0.2, to: nil).lit
    stage.show(.mark(lit: true), light: 1)
    let after = try photograph(stage, CGSize(width: 320, height: 200), after: 2.5, to: nil).lit
    #expect(after > before + 500)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"] != nil)) func snapshotsOfTheScene() throws {
    let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"])).appendingPathComponent("tour")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let stage = try #require(TourStage(format: .bgra8Unorm_srgb)), size = CGSize(width: 1800, height: 1160)
    func shot(_ name: String, _ seconds: Double) throws {
        let result = try photograph(stage, size, after: seconds, to: folder.appendingPathComponent("\(name).png"))
        print("SCENE", name, "GPU ms:", (result.gpu * 100_000).rounded() / 100)
    }
    try shot("1-dust", 1)
    stage.show(.mark(lit: true), light: 1)
    try shot("2-forming", 0.55)
    try shot("3-mark", 2)
    stage.show(.towers(lit: 1), light: 1)
    try shot("4-towers", 2.4)
    stage.show(.cross, mood: .bad)
    stage.shock(60)
    try shot("5-shock", 0.35)
    try shot("6-cross", 2)
    stage.show(.check, mood: .good)
    try shot("7-check", 2.2)
    stage.show(.shield)
    try shot("8-shield", 2.2)
    stage.show(.wall, dawn: 1)
    try shot("9-wall", 3)
}

@MainActor @Test func theTourTeachesWithTheRealKeysAndNeverSkipsTheProof() async throws {
    let tour = Tour(stage: nil, sound: TourSound())
    tour.pause = { _ in await Task.yield() }
    var seen = [tour.step]
    for _ in 0..<40 where tour.step != .ready {
        tour.next()
        for _ in 0..<20 where tour.checking { try await Task.sleep(for: .milliseconds(5)) }
        if seen.last != tour.step { seen.append(tour.step) }
    }
    #expect(seen == Tour.Step.allCases)
    #expect(Tour.Step.allCases.compactMap(\.teaches) == [.answerNext, .check, .flow])
    tour.back()
    #expect(tour.step == .shield)
    for _ in 0..<20 { tour.back() }
    #expect(tour.step == .mark)
}

@Test func safetyIsNotClaimedWithoutProof() throws {
    let bad = SecurityFact.list(.init(intact: false, hardened: false)), good = SecurityFact.list(.init(intact: true, hardened: true))
    #expect(bad.prefix(2).allSatisfy { $0.state == .broken } && good.prefix(2).allSatisfy { $0.state == .proven })
    // A real app of macOS, and a folder that is not an app.
    #expect(SecurityFact.Signature(of: URL(fileURLWithPath: "/System/Applications/Calculator.app")).intact)
    #expect(SecurityFact.Signature(of: FileManager.default.temporaryDirectory) == .init(intact: false, hardened: false))
}

@MainActor @Test func everySoundIsQuietAndEndsInSilence() throws {
    for cue in TourSound.Cue.allCases {
        let buffer = try #require(TourSound.buffer(cue)), samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        let peak = samples.map(abs).max() ?? 0
        #expect(peak > 0.03 && peak < 1.2, "\(cue) \(peak)")
        #expect(abs(samples.last ?? 1) < 0.02)
    }
}

/// The whole story in a real window, with real keys.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"] != nil)) func snapshotsOfTheTour() async throws {
    let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["ALMENA_SNAPSHOTS"])).appendingPathComponent("story")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    NSApplication.shared.setActivationPolicy(.accessory)
    defer { Localizer.shared.use("es") }
    // ALMENA_STORY chooses one, to photograph several at the same time.
    let chosen = ProcessInfo.processInfo.environment["ALMENA_STORY"]
    for (language, size) in [("es", CGSize(width: 1180, height: 760)), ("en", CGSize(width: 1180, height: 760)), ("es", CGSize(width: 720, height: 470)), ("de", CGSize(width: 750, height: 949)),
                             ("ja", CGSize(width: 1180, height: 760))]
    where chosen == nil || chosen == "\(language)-\(Int(size.width))" {
        Localizer.shared.use(language)
        let defaults = UserDefaults(suiteName: "almena.tour")!
        let work = Workspace(agents: AgentCatalog(), library: PromptLibrary(defaults: defaults), interaction: MacWorkspaceInteraction(), defaults: defaults, store: Unsaved())
        let tour = Tour(stage: TourStage(), sound: TourSound())
        tour.sound.muted = true
        tour.stage?.drawsHidden = true
        var ended = false
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: TourView(work: work, tour: tour) { ended = true }.frame(width: size.width, height: size.height))
        window.center()
        window.level = .floating
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        func press(_ text: String, _ code: UInt16, command: Bool = false, shift: Bool = false) throws {
            let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.command, .shift] : command ? .command : [], timestamp: 0, windowNumber: window.windowNumber,
                                                    context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
            if !window.performKeyEquivalent(with: key) { window.sendEvent(key) }
        }
        /// The tests do not start the app, so the system does not say that the window is visible: each image is asked for.
        func live(_ seconds: Double) async throws {
            func scene(in view: NSView?) -> MTKView? { view as? MTKView ?? view?.subviews.lazy.compactMap(scene).first }
            // A busy Mac gives fewer images each second, and the shape needs all of them to arrive.
            let end = Date.now.addingTimeInterval(seconds)
            var images = 0
            while Date.now < end || Double(images) < seconds * 50 {
                scene(in: window.contentView)?.draw()
                images += 1
                try await Task.sleep(for: .milliseconds(8))
            }
        }
        func shot(_ step: Tour.Step) async throws {
            for _ in 0..<60 where tour.step != step { try await live(0.05) }
            #expect(tour.step == step)
            try await live(step == .night ? 1.7 : 2.6)
            try save(window, to: folder.appendingPathComponent("\(language)-\(Int(size.width))-\(step.rawValue)-\(step).png"))
        }
        try await shot(.night)
        try await shot(.mark)
        try press("\r", 36); try await shot(.light)
        try press("j", 38, command: true); try await shot(.permission)
        try press("y", 16); try await shot(.claim)
        try press("u", 32, command: true); try await shot(.failed)
        try press("\r", 36); try await shot(.proven)
        try press("\r", 36); try await shot(.flow)
        try press("e", 14, shift: true); try await shot(.shield)
        try press("\r", 36); try await shot(.ready)
        try press("\u{1b}", 53)
        try await Task.sleep(for: .milliseconds(900))
        #expect(ended)
        window.close()
    }
}

private struct Unsaved: WorkspaceStoring {
    func load() -> SavedWorkspace? { nil }
    func save(_ workspace: SavedWorkspace) {}
}
