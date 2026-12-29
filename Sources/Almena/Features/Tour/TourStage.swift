import MetalKit
import SwiftUI

/// The scene of the welcome: grains with their own physics, moved and drawn by the GPU.
@MainActor
final class TourStage: NSObject, MTKViewDelegate {
    struct Frame {
        var clock = SIMD4<Float>(0, 1 / 120, 1.6, 760)
        var pointer = SIMD4<Float>(0, 0, 0, 0)
        var shock = SIMD4<Float>(0, 0, 10, 0)
        var tint = SIMD4<Float>(0.24, 0.42, 1.0, 2.2)
        var mood = SIMD4<Float>(0, 0, 0, 0)
        var light = SIMD4<Float>(0, 0, 0, 0)
        var view = SIMD4<Float>(1, TourShape.lift, 0, 0)
    }

    let device: MTLDevice
    let count: Int
    private let queue: MTLCommandQueue
    private let movement: MTLComputePipelineState
    private let grainsLook: MTLRenderPipelineState
    private let skyLook: MTLRenderPipelineState
    private let grains: MTLBuffer
    private var goals: MTLBuffer
    private var known: [TourShape: MTLBuffer] = [:]
    private(set) var frame = Frame()
    /// A covered window rests, to save battery. The documentation images do not have that notice.
    var drawsHidden = false
    private var last: CFTimeInterval?
    private var pending: Double = 0

    // Where each thing is going. The frame follows softly.
    private var pointer = SIMD2<Float>(0, 0)
    private var touching: Float = 0
    private var mood = SIMD4<Float>(0, 0, 0, 0)
    private var lamp = SIMD4<Float>(0, 0, 0, 0)
    /// The wall crosses the window from side to side, so it does not shrink.
    private var shrinks = true

    init?(device: MTLDevice? = MTLCreateSystemDefaultDevice(), format: MTLPixelFormat = .rgba16Float, count: Int? = nil) {
        guard let device, let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: TourShaders.source, options: nil),
              let move = library.makeFunction(name: "move"), let movement = try? device.makeComputePipelineState(function: move) else { return nil }
        // Older or resting Macs draw fewer.
        let light = ProcessInfo.processInfo.isLowPowerModeEnabled || !device.supportsFamily(.apple7)
        let count = count ?? (light ? 36_000 : 110_000)
        func look(_ vertex: String, _ fragment: String, adds: Bool) -> MTLRenderPipelineState? {
            let plan = MTLRenderPipelineDescriptor()
            plan.vertexFunction = library.makeFunction(name: vertex)
            plan.fragmentFunction = library.makeFunction(name: fragment)
            let color = plan.colorAttachments[0]!
            color.pixelFormat = format
            color.isBlendingEnabled = adds
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .zero
            color.destinationAlphaBlendFactor = .one
            return try? device.makeRenderPipelineState(descriptor: plan)
        }
        guard let sparks = look("spark", "glow", adds: true), let sky = look("sky", "night", adds: false) else { return nil }
        var dice = TourShape.Dice(state: 7)
        let start = (0..<count).flatMap { _ -> [SIMD4<Float>] in
            [SIMD4(dice.next() * 4 - 2, dice.next() * 2.4 - 1.2, dice.next() * 1.6 - 0.8, dice.next()), .zero]
        }
        guard let grains = device.makeBuffer(bytes: start, length: start.count * MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared),
              let goals = Self.buffer(.dust, count, device) else { return nil }
        self.device = device
        self.queue = queue
        self.movement = movement
        self.count = count
        self.grains = grains
        self.goals = goals
        grainsLook = sparks
        skyLook = sky
        super.init()
        known[.dust] = goals
    }

    private static func buffer(_ shape: TourShape, _ count: Int, _ device: MTLDevice) -> MTLBuffer? {
        device.makeBuffer(bytes: shape.goals(count), length: count * MemoryLayout<SIMD4<Float>>.stride, options: .storageModeShared)
    }

    // MARK: Directing

    enum Mood { case calm, bad, good }

    func show(_ shape: TourShape, mood: Mood = .calm, light: Float = 0, dawn: Float = 0, again: Bool = true) {
        if known[shape] == nil { known[shape] = Self.buffer(shape, count, device) }
        guard let next = known[shape] else { return }
        if goals !== next {
            goals = next
            if again { frame.pointer.w = 0 }
        }
        shrinks = shape != .wall
        let place = shape.lamp
        if lamp.z == 0 { frame.light.x = place.x; frame.light.y = place.y }
        lamp = SIMD4(place.x, place.y, light, dawn)
        switch mood {
        case .calm: self.mood = SIMD4(self.mood.x, self.mood.y, self.mood.z, 0)
        case .bad: self.mood = SIMD4(1.0, 0.10, 0.10, 1)
        case .good: self.mood = SIMD4(0.10, 0.85, 0.32, 1)
        }
    }

    /// How much the shapes shrink in a window with these proportions.
    static func fit(_ size: CGSize) -> CGFloat { min(1, size.width / max(1, size.height) / 1.4) }

    private func scene(_ place: SIMD2<Float>) -> SIMD2<Float> {
        SIMD2(place.x / frame.view.x, frame.view.y + (place.y - frame.view.y) / frame.view.x)
    }

    func shock(_ power: Float, at place: SIMD2<Float> = SIMD2(0, TourShape.lift)) {
        let place = scene(place)
        frame.shock = SIMD4(place.x, place.y, 0, power)
    }

    /// In the coordinates of the scene. Nil when the pointer leaves.
    func point(_ place: SIMD2<Float>?) {
        if let place { pointer = scene(place) }
        touching = place == nil ? 0 : 1
    }

    // MARK: Drawing

    private func advance(_ step: Float) {
        frame.clock.x += step
        frame.clock.y = step
        frame.pointer.w += step
        frame.shock.z += step
        let soft = 1 - exp(-5 * step), slow = 1 - exp(-1.6 * step)
        // Only a moving pointer pushes: when it stops, the shape heals.
        let hurry = min(1, simd_distance(pointer, SIMD2(frame.pointer.x, frame.pointer.y)) * 5)
        frame.pointer.x += (pointer.x - frame.pointer.x) * soft
        frame.pointer.y += (pointer.y - frame.pointer.y) * soft
        frame.pointer.z += (touching * hurry * 34 - frame.pointer.z) * soft
        frame.mood += (mood - frame.mood) * soft
        frame.light.x += (lamp.x - frame.light.x) * soft
        frame.light.y += (lamp.y - frame.light.y) * soft
        frame.light.z += (lamp.z - frame.light.z) * soft
        frame.light.w += (lamp.w - frame.light.w) * slow
    }

    /// Moves everything for some time and draws it once.
    @discardableResult
    func render(_ pass: MTLRenderPassDescriptor, size: CGSize, seconds: Double, showing drawable: MTLDrawable? = nil) -> MTLCommandBuffer? {
        frame.clock.z = Float(size.width / max(1, size.height))
        frame.clock.w = Float(size.height)
        frame.view.x = shrinks ? Float(Self.fit(size)) : 1
        guard let commands = queue.makeCommandBuffer() else { return nil }
        // Steps of the same length, whatever the refresh rate of the screen.
        pending = min(pending + seconds, 0.05)
        while pending >= 1 / 120 {
            pending -= 1 / 120
            advance(1 / 120)
            guard let encoder = commands.makeComputeCommandEncoder() else { return nil }
            encoder.setComputePipelineState(movement)
            encoder.setBuffer(grains, offset: 0, index: 0)
            encoder.setBuffer(goals, offset: 0, index: 1)
            encoder.setBytes(&frame, length: MemoryLayout<Frame>.stride, index: 2)
            encoder.dispatchThreadgroups(MTLSize(width: (count + 63) / 64, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 64, height: 1, depth: 1))
            encoder.endEncoding()
        }
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setVertexBuffer(grains, offset: 0, index: 0)
        encoder.setVertexBuffer(goals, offset: 0, index: 1)
        encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 2)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 2)
        encoder.setRenderPipelineState(skyLook)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(grainsLook)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
        encoder.endEncoding()
        if let drawable { commands.present(drawable) }
        commands.commit()
        return commands
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard drawsHidden || view.window?.occlusionState.contains(.visible) == true else { last = nil; return }
        let now = CACurrentMediaTime()
        let seconds = last.map { now - $0 } ?? 1 / 120
        last = now
        // In a screen that can shine more than white, the lamp does.
        frame.tint.w = Float(min(3.2, max(1.2, view.window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1)))
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
        render(pass, size: view.drawableSize, seconds: seconds, showing: drawable)
    }
}

struct TourScene: NSViewRepresentable {
    let stage: TourStage

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: stage.device)
        view.colorPixelFormat = .rgba16Float
        view.delegate = stage
        if let layer = view.layer as? CAMetalLayer {
            layer.wantsExtendedDynamicRangeContent = true
            layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        }
        view.preferredFramesPerSecond = NSScreen.main?.maximumFramesPerSecond ?? 60
        return view
    }
    func updateNSView(_ view: MTKView, context: Context) {}
    static func dismantleNSView(_ view: MTKView, coordinator: ()) { view.isPaused = true; view.delegate = nil }
}
