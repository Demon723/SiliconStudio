import SwiftUI
import SceneKit
import simd

// MARK: - 3D hardware viewport (SceneKit)

/// SCNView subclass that forwards middle-button drags to a pan handler —
/// SceneKit's camera control leaves the middle button unbound.
final class PanSCNView: SCNView {
    var panHandler: ((NSEvent) -> Void)?

    override func otherMouseDragged(with event: NSEvent) {
        if let panHandler { panHandler(event) }
        super.otherMouseDragged(with: event)
    }
}

/// NSViewRepresentable wrapping an SCNView. Rebuilds the scene whenever the
/// project changes; exposes orbit/zoom via `allowsCameraControl`.
struct Hardware3DViewport: NSViewRepresentable {
    let project: HardwareProject?
    var showEnclosure: Bool = true
    var explodeAmount: Double = 0.0   // 0…1
    var highlightRefs: Set<String> = []  // DRC/net-selected components
    /// Camera preset index (0 iso, 1 top, 2 front, 3 side); tick re-triggers.
    var cameraPreset: Int = 0
    var cameraPresetTick: Int = 0
    /// Net name to highlight — its routed copper glows accent-orange.
    var highlightNet: String? = nil
    var dropHotspots: [DropHotspot] = []
    var diffItems: [HWDiffItem] = []
    var gazedRef: String? = nil
    var onGaze: ((String?) -> Void)? = nil
    var onClick: ((String?) -> Void)? = nil
    /// Live "board powered" simulation: neon energy packets flow along nets.
    var operating: Bool = false

    func makeNSView(context: Context) -> SCNView {
        let view = PanSCNView()
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 1)
        view.antialiasingMode = .multisampling8X
        view.makeGlassTransparent()
        context.coordinator.sceneView = view
        view.delegate = context.coordinator
        context.coordinator.onGaze = onGaze
        context.coordinator.onClick = onClick
        context.coordinator.operating = operating
        // Hover + click tracking for "Look & Ask" and component details.
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                  owner: context.coordinator,
                                  userInfo: nil)
        view.addTrackingArea(area)
        view.panHandler = { [weak coord = context.coordinator] event in
            coord?.handleMiddleDrag(event)
        }
        context.coordinator.installClickMonitor()
        rebuild(context: context)
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        context.coordinator.onGaze = onGaze
        context.coordinator.onClick = onClick
        context.coordinator.operating = operating
        // Rebuild only when the project actually changed; toggles just
        // re-apply explode offsets / enclosure visibility.
        if context.coordinator.lastCameraTick != cameraPresetTick {
            context.coordinator.lastCameraTick = cameraPresetTick
            applyCameraPreset(preset: cameraPreset, context: context)
        }
        if context.coordinator.lastProjectID != project?.id ||
           context.coordinator.lastHighlight != highlightRefs ||
           context.coordinator.lastDropCount != dropHotspots.count ||
           context.coordinator.lastGazed != gazedRef ||
           context.coordinator.lastHighlightNet != highlightNet ||
           context.coordinator.lastOperating != operating {
            rebuild(context: context)
        } else {
            applyExplode(context: context)
        }
    }

    /// Animates the orbit camera to a named viewpoint. The camera's
    /// SCNLookAtConstraint keeps it aimed at the board center.
    private func applyCameraPreset(preset: Int, context: Context) {
        guard let view = context.coordinator.sceneView,
              let cam = view.pointOfView, let p = project else { return }
        let d = CGFloat(max(p.pcbWidthMm, p.pcbHeightMm,
                            p.enclosure.widthMm, p.enclosure.heightMm))
        let targets = [
            SCNVector3(0.65 * d, -1.45 * d, 1.9 * d),   // isometric
            SCNVector3(0, 0, 2.8 * d),                   // top
            SCNVector3(0, -2.2 * d, 0.5 * d),            // front
            SCNVector3(2.2 * d, 0, 0.5 * d),             // side
        ]
        cam.runAction(.move(to: targets[min(max(preset, 0), 3)], duration: 0.7))
        // Re-frame on the board: presets reset any accumulated pan offset.
        context.coordinator.panTarget?.simdWorldPosition = .zero
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        weak var sceneView: SCNView?
        private var scene: SCNScene?
        /// Named groups used for explode offsets and visibility toggles.
        var explodeNodes: [(SCNNode, CGFloat, CGFloat)] = []
        var enclosureRoot: SCNNode?
        // LOD state — materials & groups swapped by camera distance
        var pcbMaterial: SCNMaterial?
        var shellMaterial: SCNMaterial?
        var viaGroup: SCNNode?
        var dieGroup: SCNNode?
        var mainChipNode: SCNNode?
        var lastProjectID: UUID?
        var lastHighlight: Set<String> = []
        var lastHighlightNet: String?
        var lastCameraTick = -1
        var lastDropCount = -1
        var lastGazed: String?
        var lastOperating = false
        var onGaze: ((String?) -> Void)?
        var onClick: ((String?) -> Void)?
        var operating = false
        /// Movable look-at target — middle-drag pans camera + target together.
        var panTarget: SCNNode?
        /// Neon energy packets flowing along routed traces (live sim mode).
        var energyPulses: [EnergyPulse] = []
        /// Shared trace materials whose emission is pulsed while operating.
        var traceGlowMats: [SCNMaterial] = []

        // MARK: Gaze hit-testing ("Look & Ask")

        @objc func mouseMoved(with event: NSEvent) {
            guard let view = sceneView else { return }
            let local = view.convert(event.locationInWindow, from: nil)
            let hit = view.hitTest(local, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
            var ref: String? = nil
            if let node = hit.first?.node {
                var n: SCNNode? = node
                while let cur = n {
                    if let name = cur.name, !name.isEmpty,
                       name.range(of: #"^[A-Z]+[0-9]+$"#, options: .regularExpression) != nil {
                        ref = name; break
                    }
                    n = cur.parent
                }
            }
            if ref != lastGazed {
                lastGazed = ref
                onGaze?(ref)
            }
        }

        /// Middle-mouse-button drag pans the camera (grab-and-drag, like CAD).
        /// SceneKit's camera control doesn't bind the middle button; the
        /// PanSCNView subclass forwards these events here. Both the camera
        /// and its look-at target translate together — pure pan, no rotation.
        func handleMiddleDrag(_ event: NSEvent) {
            guard event.buttonNumber == 2, let view = sceneView,
                  let cam = view.pointOfView, let target = panTarget else { return }
            let camPos = cam.simdWorldPosition
            let tgtPos = target.simdWorldPosition
            let dist = simd_length(camPos - tgtPos)
            guard dist > 1 else { return }
            let viewH = max(view.bounds.height, 1)
            let fovDeg = Double(cam.camera?.fieldOfView ?? 60)
            let worldPerPixel = Double(dist) * 2.0 * tan(fovDeg * .pi / 360.0) / Double(viewH)
            let scale = Float(worldPerPixel)
            let orient = cam.simdWorldOrientation
            let right = orient.act(SIMD3<Float>(1, 0, 0))
            let up = orient.act(SIMD3<Float>(0, 1, 0))
            let dx = Float(event.deltaX) * scale
            let dy = Float(event.deltaY) * scale
            // Content follows the cursor: drag right → scene moves right.
            let delta = -(right * dx) - (up * dy)
            cam.simdWorldPosition = camPos + delta
            target.simdWorldPosition = tgtPos + delta
        }

        // MARK: Click selection (floating component details)

        private var clickMonitor: Any?
        private var pressWindowPoint: NSPoint?

        /// Component reference under a window-space point, or nil for empty space.
        private func componentRef(atWindowPoint p: NSPoint) -> String? {
            guard let view = sceneView else { return nil }
            let local = view.convert(p, from: nil)
            let hit = view.hitTest(local,
                                   options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
            guard let node = hit.first?.node else { return nil }
            var n: SCNNode? = node
            while let cur = n {
                if let name = cur.name, !name.isEmpty,
                   name.range(of: #"^[A-Z]+[0-9]+$"#, options: .regularExpression) != nil {
                    return name
                }
                n = cur.parent
            }
            return nil
        }

        /// Watches left mouse down/up; fires `onClick` only for a true click
        /// (≤4px of travel) so orbit/zoom drags never select or deselect.
        func installClickMonitor() {
            clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
                guard let self, let view = self.sceneView,
                      event.window === view.window else { return event }
                switch event.type {
                case .leftMouseDown:
                    self.pressWindowPoint = event.locationInWindow
                case .leftMouseUp:
                    defer { self.pressWindowPoint = nil }
                    guard let start = self.pressWindowPoint else { return event }
                    let moved = hypot(event.locationInWindow.x - start.x,
                                      event.locationInWindow.y - start.y)
                    if moved <= 4 {
                        self.onClick?(self.componentRef(atWindowPoint: event.locationInWindow))
                    }
                default: break
                }
                return event
            }
        }

        deinit {
            if let monitor = clickMonitor { NSEvent.removeMonitor(monitor) }
        }

        func applyExplode(_ amount: Double, showEnclosure: Bool) {
            for (node, baseZ, travel) in explodeNodes {
                node.position.z = baseZ + travel * CGFloat(amount)
            }
            enclosureRoot?.isHidden = !showEnclosure
        }

        // MARK: Continuous LOD zoom

        /// Distance-driven material/visibility transitions:
        /// >160mm full product · 60-160 casing wireframe + board translucent ·
        /// 25-60 buried vias visible, casing hidden · <25 inside SoC die view.
        func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
            guard let cam = sceneView?.pointOfView else { return }
            let d = simd_length(cam.simdWorldPosition - SIMD3<Float>(0, 8, 0))

            let zone = LODZone.zone(forDistance: d)
            shellMaterial?.fillMode = zone.casingWireframe ? .lines : .fill
            pcbMaterial?.transparency = CGFloat(zone.boardTransparency)
            pcbMaterial?.fillMode = .fill
            viaGroup?.isHidden = !zone.showVias
            dieGroup?.isHidden = !zone.showDie
            enclosureRoot?.isHidden = zone.casingHidden
            // Die activity pulse
            if let die = dieGroup, !die.isHidden {
                let pulse = 0.6 + 0.4 * sin(Float(time) * 4)
                die.childNodes.forEach {
                    $0.opacity = CGFloat(pulse)
                    $0.geometry?.firstMaterial?.emission.intensity = CGFloat(pulse * 0.8)
                }
            }
            // Live board simulation: neon packets ride the routed traces and
            // the copper itself breathes with a soft emissive shimmer.
            if operating, !energyPulses.isEmpty {
                for pulse in energyPulses {
                    let travel = time * Double(pulse.speed) + Double(pulse.phase)
                    var d = Float(travel.truncatingRemainder(dividingBy: Double(pulse.total)))
                    if d < 0 { d += pulse.total }
                    var i = 0
                    while i + 1 < pulse.cum.count && pulse.cum[i + 1] <= d { i += 1 }
                    i = min(i, pulse.pts.count - 2)
                    let a = pulse.pts[i]
                    let b = pulse.pts[i + 1]
                    let span = pulse.cum[i + 1] - pulse.cum[i]
                    let tt = span > 0 ? CGFloat(d - pulse.cum[i]) / CGFloat(span) : 0
                    pulse.node.position = SCNVector3(
                        a.x + (b.x - a.x) * tt,
                        a.y + (b.y - a.y) * tt,
                        a.z + (b.z - a.z) * tt)
                }
                let shimmer = CGFloat(0.28 + 0.14 * sin(Float(time) * 5))
                for m in traceGlowMats { m.emission.intensity = shimmer }
            } else {
                for m in traceGlowMats where m.emission.intensity != 0 {
                    m.emission.intensity = 0
                }
            }
        }
    }

    private func rebuild(context: Context) {
        let coord = context.coordinator
        guard let project else {
            coord.sceneView?.scene = nil
            coord.lastProjectID = nil
            return
        }
        let (scene, cameraNode) = assembleScene(project: project, coord: coord)
        coord.sceneView?.scene = scene
        coord.sceneView?.pointOfView = cameraNode
        // Rebuilds reset the camera to the default iso view — restore an
        // explicitly chosen preset so it survives project mutations.
        if cameraPresetTick > 0 && cameraPreset != 0 {
            applyCameraPreset(preset: cameraPreset, context: context)
        }
        applyExplode(context: context)
    }

    /// Builds the full SceneKit scene for a project. Returns the scene plus
    /// its dedicated orbit camera node.
    private func assembleScene(project: HardwareProject,
                               coord: Coordinator) -> (SCNScene, SCNNode) {
        let scene = SCNScene()
        // Transparent so the window's frosted-glass backdrop shows through
        // behind the board (see Glass.swift / VisualEffectView).
        scene.background.contents = NSColor.clear

        // Soft key + fill + rim lights for dimensional shading.
        let key = SCNNode.light()
        key.light?.type = .omni
        key.light?.intensity = 2200
        key.light?.castsShadow = true
        key.light?.shadowRadius = 6
        key.light?.shadowSampleCount = 16
        key.light?.shadowColor = NSColor(white: 0, alpha: 0.55)
        key.light?.automaticallyAdjustsShadowProjection = true
        key.position = SCNVector3(80, 120, 160)
        scene.rootNode.addChildNode(key)
        let fill = SCNNode.light()
        fill.light?.type = .omni
        fill.light?.intensity = 900
        fill.light?.castsShadow = true
        fill.light?.shadowRadius = 10
        fill.light?.shadowSampleCount = 8
        fill.light?.shadowColor = NSColor(white: 0, alpha: 0.35)
        fill.position = SCNVector3(-120, -60, 80)
        scene.rootNode.addChildNode(fill)
        // Cool rim light from behind-below to edge-light the board and parts.
        let rim = SCNNode.light()
        rim.light?.type = .omni
        rim.light?.intensity = 1400
        rim.light?.color = NSColor(srgbRed: 0.55, green: 0.7, blue: 1.0, alpha: 1)
        rim.position = SCNVector3(-60, -160, -140)
        scene.rootNode.addChildNode(rim)
        scene.rootNode.addChildNode(SCNNode.lightAmbient(intensity: 750))

        // Studio environment for PBR reflections on metals/copper.
        scene.lightingEnvironment.contents = Self.envGradient
        scene.lightingEnvironment.intensity = 0.55

        var explode: [(SCNNode, CGFloat, CGFloat)] = []
        buildPCB(project, into: scene, coord: coord)
        buildTraces(project, into: scene, coord: coord,
                    highlightNet: highlightNet)
        buildEnergyFlow(project, into: scene, coord: coord)
        buildComponents(project, into: scene, explode: &explode,
                        highlightRefs: highlightRefs, coord: coord)
        let encRoot = buildEnclosure(project, into: scene, coord: coord)
        explode.append((encRoot, encRoot.position.z, 34))

        // Buried copper via field (visible when board goes translucent).
        let viaGroup = SCNNode()
        viaGroup.name = "vias"
        let viaMat = material(0xEBB838, metallic: 0.9, roughness: 0.3)
        let step: CGFloat = 8
        var gx = -project.pcbWidthMm / 2 + 4
        while gx < project.pcbWidthMm / 2 {
            var gy = -project.pcbHeightMm / 2 + 4
            while gy < project.pcbHeightMm / 2 {
                let via = SCNNode(geometry: SCNCylinder(radius: 0.35,
                                                        height: project.pcbThicknessMm))
                via.geometry?.firstMaterial = viaMat
                via.eulerAngles.x = .pi / 2   // cylinder axis Y → stand up through board Z
                via.position = SCNVector3(gx, gy, 0)
                viaGroup.addChildNode(via)
                gy += step
            }
            gx += step
        }
        scene.rootNode.addChildNode(viaGroup)
        coord.viaGroup = viaGroup
        viaGroup.isHidden = true

        // SoC die view: colored functional blocks inside the main chip.
        let dieGroup = SCNNode()
        dieGroup.name = "die"
        if let chip = coord.mainChipNode {
            let blockDefs: [(name: String, dx: CGFloat, dy: CGFloat, color: UInt32)] = [
                ("CPU", -3, 2, 0xFF6A3D), ("GPU", 3, 2, 0x4A78FF),
                ("NPU", 0, -3, 0x2ED47A), ("SRAM", -3, -2, 0xFFD60A),
                ("I/O", 3, -2, 0x8E5BD6),
            ]
            for b in blockDefs {
                let blk = boxNode(width: 4.5, height: 4.5, depth: 0.8,
                                  material: material(b.color, roughness: 0.3,
                                                      emissive: b.color),
                                  chamfer: 0.3)
                guard let chipGeo = chip.geometry else { continue }
                blk.position = SCNVector3(b.dx, b.dy, chipGeo.boundingBox.max.z + 0.5)
                blk.name = b.name
                dieGroup.addChildNode(blk)
            }
            chip.addChildNode(dieGroup)
        }
        coord.dieGroup = dieGroup
        dieGroup.isHidden = true

        // Stagger explode travel per node so assembly cascades.
        coord.explodeNodes = explode.enumerated().map {
            ($0.element.0, $0.element.1, $0.element.2 + CGFloat($0.offset) * 1.6)
        }
        coord.enclosureRoot = encRoot
        coord.lastProjectID = project.id
        coord.lastHighlight = highlightRefs
        coord.lastHighlightNet = highlightNet
        coord.lastDropCount = dropHotspots.count
        coord.lastGazed = gazedRef
        coord.lastOperating = operating

        // Hardware diff ghost overlays: green=added/moved, red=removed.
        for item in diffItems {
            guard let pos = item.newPos ?? item.oldPos else { continue }
            let isAdd = item.kind != .removed
            let ghost = SCNNode(geometry: SCNBox(width: 8, height: 8, length: 2,
                                                 chamferRadius: 0.5))
            ghost.geometry?.firstMaterial = material(
                isAdd ? 0x2ED47A : 0xFF453A,
                roughness: 0.4, transparency: 0.55,
                emissive: isAdd ? 0x2ED47A : 0xFF453A)
            ghost.position = SCNVector3(CGFloat(pos.x), CGFloat(pos.y), 20)
            scene.rootNode.addChildNode(ghost)
        }
        // Gaze indicator: soft blue outline on the hovered component.
        if let g = gazedRef,
           let comp = project.components.first(where: { $0.reference == g }) {
            let gx = CGFloat(comp.xMm - project.pcbWidthMm / 2)
            let gy = -CGFloat(comp.yMm - project.pcbHeightMm / 2)
            let ring = SCNNode(geometry: SCNBox(width: CGFloat(comp.widthMm + 3),
                                                height: CGFloat(comp.heightMm + 3),
                                                length: 1, chamferRadius: 0.8))
            ring.geometry?.firstMaterial = material(0x4A78FF, roughness: 0.5,
                                                     transparency: 0.35,
                                                     emissive: 0x4A78FF)
            ring.position = SCNVector3(gx, gy, 15)
            scene.rootNode.addChildNode(ring)
        }
        // Drop-test stress hotspots (red glow spheres).
        for spot in dropHotspots {
            let s = SCNNode(geometry: SCNSphere(radius: 3.5))
            s.geometry?.firstMaterial = material(0xFF453A, roughness: 0.4,
                                                 emissive: 0xFF453A)
            s.position = SCNVector3(spot.position.x, spot.position.y, spot.position.z)
            scene.rootNode.addChildNode(s)
        }

        // Dedicated orbit camera looking at board center.
        let cameraNode = SCNNode()
        cameraNode.name = "camera"
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 1
        cameraNode.camera?.zFar = 2000
        // HDR post stack: bloom on emissives/brights, screen-space AO for
        // contact grounding, subtle chromatic fringe + vignette.
        cameraNode.camera?.wantsHDR = true
        cameraNode.camera?.bloomIntensity = 0.45
        cameraNode.camera?.bloomThreshold = 0.55
        cameraNode.camera?.bloomBlurRadius = 10
        cameraNode.camera?.screenSpaceAmbientOcclusionIntensity = 0.9
        cameraNode.camera?.screenSpaceAmbientOcclusionRadius = 6
        cameraNode.camera?.colorFringeIntensity = 0.35
        cameraNode.camera?.vignettingIntensity = 0.3
        cameraNode.camera?.vignettingPower = 6
        // Auto-exposure keeps metals from clipping under the HDR lights.
        cameraNode.camera?.wantsExposureAdaptation = true
        cameraNode.camera?.exposureOffset = 0.15
        cameraNode.camera?.minimumExposure = -2
        cameraNode.camera?.maximumExposure = 3
        cameraNode.position = SCNVector3(60, -140, 200)
        // Dedicated pan target (origin) so middle-drag can translate the
        // view without dragging the whole scene graph.
        let panTarget = SCNNode()
        panTarget.name = "panTarget"
        scene.rootNode.addChildNode(panTarget)
        coord.panTarget = panTarget
        cameraNode.constraints = [SCNLookAtConstraint(target: panTarget)]
        scene.rootNode.addChildNode(cameraNode)

        return (scene, cameraNode)
    }

    /// Headless scene snapshot for offscreen verification (no window needed).
    @MainActor
    func debugSnapshot(size: CGSize = CGSize(width: 960, height: 640)) -> NSImage? {
        guard let project else { return nil }
        let coord = Coordinator()
        let view = SCNView(frame: NSRect(origin: .zero, size: size))
        // Mirror makeNSView settings exactly.
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.backgroundColor = NSColor(calibratedWhite: 0.07, alpha: 1)
        view.antialiasingMode = .multisampling8X
        coord.sceneView = view
        view.delegate = coord
        let (scene, cameraNode) = assembleScene(project: project, coord: coord)
        // Offscreen snapshots keep the opaque dark backdrop for legibility.
        scene.background.contents = NSColor(calibratedWhite: 0.08, alpha: 1)
        view.scene = scene
        view.pointOfView = cameraNode
        view.layoutSubtreeIfNeeded()
        // Let the render loop run the LOD delegate a few times.
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        view.layoutSubtreeIfNeeded()
        return view.snapshot()
    }

    private func applyExplode(context: Context) {
        context.coordinator.applyExplode(explodeAmount, showEnclosure: showEnclosure)
    }

    /// Parses "#RRGGBB" (or "RRGGBB") into a UInt32 color.
    private func maskHex(_ hex: String?) -> UInt32? {
        guard var s = hex?.trimmingCharacters(in: .whitespaces) else { return nil }
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return v
    }

    // MARK: Builders (units: 1 = 1 mm, Z up through board thickness)

    /// Build an NSImage from raw RGBA bytes — deterministic, no colorspace
    /// ambiguity (NSBitmapImageRep.setColor warns and can corrupt textures).
    private static func cgImage(width: Int, height: Int,
                                _ fill: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> NSImage {
        let bpr = width * 4
        var px = [UInt8](repeating: 255, count: height * bpr)
        for y in 0..<height { for x in 0..<width {
            let (r, g, b, a) = fill(x, y)
            let i = y * bpr + x * 4
            px[i] = r; px[i + 1] = g; px[i + 2] = b; px[i + 3] = a
        }}
        let cs = CGColorSpaceCreateDeviceRGB()
        let provider = CGDataProvider(data: Data(px) as CFData)!
        let img = CGImage(width: width, height: height, bitsPerComponent: 8,
                          bitsPerPixel: 32, bytesPerRow: bpr, space: cs,
                          bitmapInfo: CGBitmapInfo(rawValue:
                              CGBitmapInfo.byteOrder32Big.rawValue |
                              CGImageAlphaInfo.noneSkipLast.rawValue),
                          provider: provider, decode: nil,
                          shouldInterpolate: true, intent: .defaultIntent)!
        return NSImage(cgImage: img, size: NSSize(width: width, height: height))
    }

    /// Shared procedural textures for material realism.
    /// Woven fiberglass FR4: alternating warp/weft threads (4px pitch) plus
    /// deterministic resin grain — reads as real solder-mask weave up close
    /// instead of sparkling per-pixel noise.
    private static let fr4Noise: NSImage = cgImage(width: 128, height: 128) { x, y in
        let tx = x / 4, ty = y / 4
        let over = (tx + ty) % 2 == 0
        let thread = over ? (x % 4) : (y % 4)
        let grain = (x &* 73856093) ^ (y &* 19349663)
        let g = Int((grain & 0x7FFF) % 18)
        let v = 208 + thread * 9 + g
        return (UInt8(min(255, v)), UInt8(min(255, v - 3)),
                UInt8(min(255, v - 8)), 255)
    }

    /// Studio environment for PBR reflections on metals/copper.
    /// 256×128 equirectangular "photo studio": dark floor, mid-gray horizon,
    /// and four softbox cards (key, fill, rim, top) so metals pick up
    /// believable elongated highlights instead of a flat gradient wash.
    private static let envGradient: NSImage = {
        let W: CGFloat = 256, H: CGFloat = 128
        let img = NSImage(size: NSSize(width: W, height: H))
        img.lockFocus()
        let bg = NSGradient(colors: [NSColor(white: 0.85, alpha: 1),   // top sky
                                     NSColor(white: 0.38, alpha: 1),   // horizon
                                     NSColor(white: 0.10, alpha: 1),   // lower wall
                                     NSColor(white: 0.02, alpha: 1)])! // floor
        bg.draw(in: NSRect(x: 0, y: 0, width: W, height: H),
                relativeCenterPosition: .zero)
        func softbox(_ r: NSRect, _ alpha: CGFloat) {
            NSColor(white: 1.0, alpha: alpha).setFill()
            NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
        }
        // Key softbox upper-left, fill upper-right, overhead top-light card,
        // floor bounce strip — a classic 3-point studio rig.
        softbox(NSRect(x: 18, y: 78, width: 74, height: 34), 0.95)
        softbox(NSRect(x: 150, y: 74, width: 66, height: 26), 0.55)
        softbox(NSRect(x: 96, y: 96, width: 60, height: 18), 0.8)
        softbox(NSRect(x: 40, y: 8, width: 176, height: 7), 0.35)
        img.unlockFocus()
        return img
    }()

    /// Brushed-metal roughness map: vertical streaks for anisotropic sheen
    /// on pins, connectors, shield cans, and machined edges.
    private static let brushedMetal: NSImage = {
        var streaks = [CGFloat](repeating: 0.3, count: 128)
        var prev: CGFloat = 0.3
        for x in 0..<128 {
            prev = min(0.55, max(0.12, prev + CGFloat.random(in: -0.09...0.09)))
            streaks[x] = prev
        }
        return cgImage(width: 128, height: 32) { x, _ in
            let v = UInt8(streaks[x] * 255)
            return (v, v, v, 255)
        }
    }()

    /// Radial gradient: bright center → dark edge (studio sweep / backdrop).
    private static func radialGradient(size: Int, inner: CGFloat,
                                       outer: CGFloat) -> NSImage {
        let c = CGFloat(size) / 2
        return cgImage(width: size, height: size) { x, y in
            let dx = CGFloat(x) - c, dy = CGFloat(y) - c
            let d = min(1, sqrt(dx * dx + dy * dy) / c)
            let v = UInt8(((inner + (outer - inner) * d) * 255).rounded())
            return (v, v, v, 255)
        }
    }

    private static let backdropGradient = radialGradient(size: 256, inner: 0.10, outer: 0.03)

    private func material(_ hex: UInt32, metallic: CGFloat = 0.0,
                          roughness: CGFloat = 0.6,
                          transparency: CGFloat = 1.0,
                          emissive: UInt32? = nil) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(hex: hex)
        // FR4 grain on dielectric surfaces tones down the flat cartoon look.
        if metallic < 0.5 && roughness > 0.4 {
            m.multiply.contents = Self.fr4Noise
        }
        m.metalness.contents = NSNumber(value: metallic)
        // Machined metals get directional sheen streaks via a roughness map.
        if metallic >= 0.7 {
            m.roughness.contents = Self.brushedMetal
        } else {
            m.roughness.contents = NSNumber(value: roughness)
        }
        m.transparency = transparency
        if let e = emissive { m.emission.contents = NSColor(hex: e) }
        if transparency < 1 { m.blendMode = .alpha }
        return m
    }

    private func boxNode(width: CGFloat, height: CGFloat, depth: CGFloat,
                         material mat: SCNMaterial,
                         chamfer: CGFloat = 0.4) -> SCNNode {
        let geo = SCNBox(width: width, height: height, length: depth, chamferRadius: chamfer)
        geo.materials = [mat]
        return SCNNode(geometry: geo)
    }

    /// PCB substrate: emerald FR4 with enhanced detail.
    private func buildPCB(_ p: HardwareProject, into scene: SCNScene, coord: Coordinator) {
        let pcbMat = material(maskHex(p.solderMaskColorHex) ?? 0x0B5332, roughness: 0.5)
        coord.pcbMaterial = pcbMat
        let pcb = boxNode(width: p.pcbWidthMm, height: p.pcbHeightMm,
                          depth: p.pcbThicknessMm, material: pcbMat)
        pcb.name = "pcb"
        pcb.position = SCNVector3(0, 0, 0)
        scene.rootNode.addChildNode(pcb)

        // Copper pour grid pattern (ground plane) instead of solid block.
        let pourMat = material(0xB87333, metallic: 0.85, roughness: 0.3)
        let gridPitch: CGFloat = 6
        let pourW = p.pcbWidthMm - 6, pourH = p.pcbHeightMm - 6
        var gx = -pourW / 2
        while gx < pourW / 2 {
            var gy = -pourH / 2
            while gy < pourH / 2 {
                let cell = boxNode(width: gridPitch - 0.8, height: gridPitch - 0.8,
                                   depth: 0.04, material: pourMat, chamfer: 0.05)
                cell.position = SCNVector3(gx, gy, p.pcbThicknessMm / 2 - 0.01)
                scene.rootNode.addChildNode(cell)
                gy += gridPitch
            }
            gx += gridPitch
        }

        // Edge plating: thin gold rails on all four board edges.
        let edgeMat = material(0xC9A24B, metallic: 0.9, roughness: 0.3)
        let T = p.pcbThicknessMm, W = p.pcbWidthMm, H = p.pcbHeightMm
        for s in [-1.0, 1.0] as [CGFloat] {
            let railY = boxNode(width: W, height: 0.18, depth: T,
                                material: edgeMat, chamfer: 0.04)
            railY.position = SCNVector3(0, s * (H / 2 - 0.09), 0)
            scene.rootNode.addChildNode(railY)
            let railX = boxNode(width: 0.18, height: H - 0.36, depth: T,
                                material: edgeMat, chamfer: 0.04)
            railX.position = SCNVector3(s * (W / 2 - 0.09), 0, 0)
            scene.rootNode.addChildNode(railX)
        }

        // Silkscreen: white outline rectangle + corner fiducial targets.
        let silkMat = material(0xF2F2EC, roughness: 0.85)
        let inset: CGFloat = 1.4
        let silkZ = T / 2 + 0.015
        let silkDefs: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (W - 2 * inset, 0.18, 0, H / 2 - inset), (W - 2 * inset, 0.18, 0, -H / 2 + inset),
            (0.18, H - 2 * inset - 0.36, W / 2 - inset, 0), (0.18, H - 2 * inset - 0.36, -W / 2 + inset, 0),
        ]
        for (sw, sh, sx, sy) in silkDefs {
            let line = boxNode(width: sw, height: sh, depth: 0.02,
                               material: silkMat, chamfer: 0.02)
            line.position = SCNVector3(sx, sy, silkZ)
            scene.rootNode.addChildNode(line)
        }
        // Gold fiducial pads at three corners (SMT stencil targets).
        let fidMat = material(0xE8B64C, metallic: 0.9, roughness: 0.25)
        for (fx, fy) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0)] as [(CGFloat, CGFloat)] {
            let fid = SCNNode(geometry: SCNCylinder(radius: 0.55, height: 0.04))
            fid.geometry?.firstMaterial = fidMat
            fid.eulerAngles.x = .pi / 2
            fid.position = SCNVector3(fx * (W / 2 - 4), fy * (H / 2 - 4), silkZ + 0.02)
            scene.rootNode.addChildNode(fid)
        }
        // Revision + layer-count silkscreen in the bottom-right corner.
        let rev = SCNText(string: "REV A · \(p.layerCount)L", extrusionDepth: 0.01)
        rev.font = NSFont.monospacedSystemFont(ofSize: 1.1, weight: .medium)
        rev.flatness = 0.05
        rev.materials = [silkMat]
        let revNode = SCNNode(geometry: rev)
        let rbb = rev.boundingBox
        revNode.position = SCNVector3(W / 2 - 2 - CGFloat((rbb.min.x + rbb.max.x) / 2),
                                      -H / 2 + 2.6 - CGFloat((rbb.min.y + rbb.max.y) / 2),
                                      silkZ + 0.01)
        scene.rootNode.addChildNode(revNode)

        // M2 mounting holes with copper annular rings (pads).
        let holeMat = material(0x0A0A0C, roughness: 0.9)
        let padMat = material(0xEBB838, metallic: 0.85, roughness: 0.25)
        for sx in [-1.0, 1.0] as [CGFloat] {
            for sy in [-1.0, 1.0] as [CGFloat] {
                let hx = sx * (CGFloat(p.pcbWidthMm) / 2 - 3.5)
                let hy = sy * (CGFloat(p.pcbHeightMm) / 2 - 3.5)
                // Copper annular ring (pad) around the hole.
                let ring = SCNNode(geometry: SCNTorus(ringRadius: 2.8, pipeRadius: 0.35))
                ring.geometry?.firstMaterial = padMat
                ring.eulerAngles.x = .pi / 2
                ring.position = SCNVector3(hx, hy, p.pcbThicknessMm / 2 - 0.01)
                scene.rootNode.addChildNode(ring)
                // The through-hole itself.
                let hole = SCNNode(geometry: SCNCylinder(radius: 1.6,
                                                          height: p.pcbThicknessMm + 0.4))
                hole.geometry?.firstMaterial = holeMat
                hole.eulerAngles.x = .pi / 2
                hole.position = SCNVector3(hx, hy, 0)
                scene.rootNode.addChildNode(hole)
            }
        }
    }

    /// Copper-gold traces routed by the C++ Manhattan router.
    /// Wide traces (>0.4 mm) are power rails — rendered in warmer copper;
    /// narrow ones are signals in bright gold, like a real fab house split.
    /// Both materials carry a dormant emissive channel pulsed by the live
    /// "board operating" simulation.
    private func buildTraces(_ p: HardwareProject, into scene: SCNScene,
                             coord: Coordinator, highlightNet: String?) {
        let powerMat = material(0xD08A3E, metallic: 0.88, roughness: 0.28)
        let signalMat = material(0xEBB838, metallic: 0.85, roughness: 0.25)
        // Accent-hot material for the selected net's copper.
        let hiMat = material(0xFF6A3D, metallic: 0.7, roughness: 0.22,
                             emissive: 0xFF6A3D)
        hiMat.emission.intensity = 1.1
        powerMat.emission.contents = NSColor(srgbRed: 1.0, green: 0.62,
                                             blue: 0.18, alpha: 1)
        signalMat.emission.contents = NSColor(srgbRed: 0.55, green: 0.78,
                                              blue: 1.0, alpha: 1)
        powerMat.emission.intensity = 0
        signalMat.emission.intensity = 0
        coord.traceGlowMats = [powerMat, signalMat]
        for (ti, trace) in p.routedTraces.enumerated() {
            guard trace.count >= 4 else { continue }
            let traceW = CGFloat(ti < p.routedTraceWidths.count ? p.routedTraceWidths[ti] : 0.25)
            let netIdx = ti < p.routedTraceNetIndices.count ? p.routedTraceNetIndices[ti] : -1
            let isHiNet = highlightNet != nil && netIdx >= 0 && netIdx < p.nets.count
                && p.nets[netIdx].name == highlightNet
            let segMat = isHiNet ? hiMat : (traceW > 0.4 ? powerMat : signalMat)
            for i in stride(from: 0, to: trace.count - 2, by: 2) {
                let x1 = CGFloat(trace[i]), y1 = CGFloat(trace[i + 1])
                let x2 = CGFloat(trace[i + 2]), y2 = CGFloat(trace[i + 3])
                let dx = x2 - x1, dy = y2 - y1
                let len = hypot(dx, dy)
                guard len > 0.2 else { continue }
                // Board coords (origin top-left, +y down) → centered scene XY.
                // Components use sceneY = -(yMm - H/2); traces must match or
                // copper lands mirrored vs the parts it connects.
                let cx = (x1 + x2) / 2 - p.pcbWidthMm / 2
                let cy = p.pcbHeightMm / 2 - (y1 + y2) / 2
                // Rounded trace segments with chamfer for smoother corners.
                let seg = SCNNode(geometry: SCNBox(width: len, height: max(0.15, traceW),
                                                    length: 0.08, chamferRadius: traceW * 0.4))
                seg.geometry?.firstMaterial = segMat
                seg.position = SCNVector3(cx, cy, p.pcbThicknessMm / 2 + 0.06)
                seg.eulerAngles.z = atan2(y1 - y2, x2 - x1)
                scene.rootNode.addChildNode(seg)
            }
            // Solder pads at route endpoints (first & last waypoint).
            for idx in [0, trace.count - 2] {
                let px = CGFloat(trace[idx]) - p.pcbWidthMm / 2
                let py = p.pcbHeightMm / 2 - CGFloat(trace[idx + 1])
                let pad = SCNNode(geometry: SCNCylinder(radius: max(0.55, traceW * 1.9),
                                                         height: 0.07))
                pad.geometry?.firstMaterial = segMat
                pad.eulerAngles.x = .pi / 2   // SCNCylinder axis is Y → stand it up in Z
                pad.position = SCNVector3(px, py, p.pcbThicknessMm / 2 + 0.05)
                scene.rootNode.addChildNode(pad)
            }
        }
    }

    /// Neon energy packets riding the routed traces while `operating` is on.
    /// Waypoints reuse the exact trace transform so pulses track real copper.
    private func buildEnergyFlow(_ p: HardwareProject, into scene: SCNScene,
                                 coord: Coordinator) {
        coord.energyPulses = []
        guard coord.operating else { return }
        for (ti, trace) in p.routedTraces.enumerated() {
            guard trace.count >= 4 else { continue }
            let isPower = ti < p.routedTraceWidths.count &&
                          p.routedTraceWidths[ti] > 0.4
            var pts: [SCNVector3] = []
            var cum: [Float] = [0]
            var total: Float = 0
            let z = p.pcbThicknessMm / 2 + 0.16
            for i in stride(from: 0, to: trace.count - 2, by: 2) {
                let x1 = CGFloat(trace[i]) - p.pcbWidthMm / 2
                let y1 = p.pcbHeightMm / 2 - CGFloat(trace[i + 1])
                let x2 = CGFloat(trace[i + 2]) - p.pcbWidthMm / 2
                let y2 = p.pcbHeightMm / 2 - CGFloat(trace[i + 3])
                if pts.isEmpty { pts.append(SCNVector3(x1, y1, z)) }
                pts.append(SCNVector3(x2, y2, z))
                total += Float(hypot(x2 - x1, y2 - y1))
                cum.append(total)
            }
            guard total > 2, pts.count >= 2 else { continue }
            let nPackets = min(3, max(1, Int(total / 90) + 1))
            let col: UInt32 = isPower ? 0xFFB340 : 0x4DD8FF
            for k in 0..<nPackets {
                let node = SCNNode(geometry: SCNSphere(radius: 0.8))
                let m = material(col, roughness: 0.3, emissive: col)
                m.emission.intensity = 2.4
                node.geometry?.firstMaterial = m
                node.name = "pulse"
                scene.rootNode.addChildNode(node)
                coord.energyPulses.append(EnergyPulse(
                    node: node, pts: pts, cum: cum, total: total,
                    speed: Float(26 + (ti % 7) * 4),
                    phase: Float(k) * total / Float(nPackets)))
            }
        }
    }

    /// 3D IC packages, connectors, battery, display.
    private func buildComponents(_ p: HardwareProject, into scene: SCNScene,
                                 explode: inout [(SCNNode, CGFloat, CGFloat)],
                                 highlightRefs: Set<String>, coord: Coordinator) {
        for comp in p.components {
            // Display panels are ~1 mm thick regardless of spec height —
            // clamping keeps them from rendering as chunky boxes. Known
            // catalog parts use their datasheet height; everything else
            // falls back to the per-kind default.
            let pkg = ComponentLibrary.spec(for: comp.name)
            let lname = comp.name.lowercased()
            // Antennas share the .radio kind but are passive radiators —
            // no gull-wing pins, lid, or shield can.
            let isAntenna = lname.contains("antenna") || lname.contains("helical")
            // Any named package spec carries a datasheet-ish height; only
            // the generic fallback (empty marking) defers to kind default.
            let catalogH = pkg.marking.isEmpty ? nil : pkg.heightMM
            let h = comp.kind == .display ? min(comp.heightMm, 0.9)
                    : (catalogH ?? comp.kind.defaultHeightMm)
            let isHighlighted = highlightRefs.contains(comp.reference)
            let nodeMat: SCNMaterial
            if isHighlighted {
                nodeMat = material(0xFF453A, metallic: 0.2, roughness: 0.3,
                                   emissive: 0xFF453A)
            } else {
                // Per-kind PBR response: plastic ICs matte, connectors/coins
                // metallic, battery wrap matte, display glass glossy.
                let (metal, rough): (CGFloat, CGFloat) = {
                    switch comp.kind {
                    case .ic:       return (0.15, 0.42)
                    case .connector: return (0.85, 0.30)
                    case .passive:  return (0.55, 0.35)
                    case .battery:  return (0.05, 0.55)
                    case .display:  return (0.1, 0.08)   // black glass, glossy
                    case .radio:    return (0.40, 0.35)
                    case .sensor:   return (0.50, 0.35)
                    }
                }()
                nodeMat = material(comp.kind.defaultColorHex,
                                   metallic: metal, roughness: rough)
            }
            let node = boxNode(width: comp.widthMm, height: comp.heightMm,
                               depth: h, material: nodeMat)
            // Board coords: origin top-left, Y grows downward → negate Y.
            let x = comp.xMm - p.pcbWidthMm / 2
            let y = -(comp.yMm - p.pcbHeightMm / 2)
            // zMm < 0 → bottom-mounted (opposite face); > 0 → top side.
            let topZ = p.pcbThicknessMm / 2
            let z = comp.zMm < 0 ? -topZ - h / 2 : topZ + h / 2
            node.position = SCNVector3(x, y, z)
            node.name = comp.reference
            // Board-plane rotation ("rotate U1" → 90° steps).
            node.eulerAngles.z = CGFloat(comp.rotationDeg) * .pi / 180
            explode.append((node, z, 6))
            scene.rootNode.addChildNode(node)

            // Quarter-turns for rigidly rotating detail placements.
            let quarterTurn = Int((comp.rotationDeg / 90).rounded()) & 3

            /// Detail parts must carry the reference name too, otherwise
            /// click/gaze hit-tests on pins, lids, caps and labels resolve
            /// to nil instead of this component. Positions are rotated about
            /// the component center and the part itself spins on Z, so the
            /// whole assembly (body, leads, labels) turns as one rigid piece.
            func attachDetail(_ n: SCNNode) {
                n.name = comp.reference
                if quarterTurn != 0 {
                    let dx = n.position.x - x, dy = n.position.y - y
                    let (rx, ry): (CGFloat, CGFloat) =
                        quarterTurn == 1 ? (-dy, dx) :
                        quarterTurn == 2 ? (-dx, -dy) : (dy, -dx)
                    n.position.x = x + rx
                    n.position.y = y + ry
                    n.eulerAngles.z += CGFloat(quarterTurn) * .pi / 2
                }
                scene.rootNode.addChildNode(n)
            }

            // Contact shadow pad under top-mounted parts — grounds each
            // component on the solder mask instead of floating on it.
            if comp.zMm >= 0 {
                let shadow = boxNode(width: CGFloat(comp.widthMm) + 0.9,
                                     height: CGFloat(comp.heightMm) + 0.9,
                                     depth: 0.06,
                                     material: material(0x08090B, roughness: 0.95),
                                     chamfer: 0.3)
                shadow.position = SCNVector3(x, y, topZ + 0.03)
                attachDetail(shadow)
            }

            // IC/radio package detail: datasheet pin counts/pitch per edge,
            // gull-wing pins, thermal pad, and laser marking.
            if (comp.kind == .ic || comp.kind == .radio) && comp.zMm >= 0 && !isAntenna {
                let pkg = ComponentLibrary.spec(for: comp.name)
                let pinMat = material(0xC0C6CC, metallic: 0.9, roughness: 0.35)
                let w = CGFloat(comp.widthMm), hh = CGFloat(comp.heightMm)
                // Per-edge counts: top/bottom run along X, left/right along Y.
                let edges: [(Int, CGFloat, CGFloat, CGFloat, CGFloat)] = [
                    (pkg.topPins,    0, -hh / 2 - 0.2, 1, 0),
                    (pkg.bottomPins, 0,  hh / 2 + 0.2, 1, 0),
                    (pkg.leftPins,  -w / 2 - 0.2, 0, 0, 1),
                    (pkg.rightPins,  w / 2 + 0.2, 0, 0, 1),
                ]
                for (count, ex, ey, axisX, axisY) in edges where count > 0 {
                    let span = axisX != 0 ? w - 3.6 : hh - 3.6
                    // Tiny packages (SOT-23, WLCSP) can't fit gull-wing pins —
                    // skip edges whose span is degenerate.
                    guard span > 0.8 else { continue }
                    let pitch = min(CGFloat(pkg.pitchMm), span / CGFloat(max(1, count - 1)))
                    let leadW = min(0.55, pitch * 0.8)
                    let start = -span / 2
                    for i in 0..<count {
                        let d = start + CGFloat(i) * pitch
                        // Gull-wing lead: thin flat lead sweeping from under
                        // the body edge down onto the board pad, tilted ~22°
                        // so the outer toe lands on the solder mask.
                        let lead = axisX != 0
                            ? boxNode(width: leadW, height: 1.9, depth: 0.16,
                                      material: pinMat, chamfer: 0.04)
                            : boxNode(width: 1.9, height: leadW, depth: 0.16,
                                      material: pinMat, chamfer: 0.04)
                        lead.position = SCNVector3(x + ex + d * axisX,
                                                    y + ey + d * axisY,
                                                    topZ + 0.45)
                        if axisX != 0 {
                            lead.eulerAngles.x = ey < 0 ? 0.38 : -0.38
                        } else {
                            lead.eulerAngles.y = ex < 0 ? -0.38 : 0.38
                        }
                        explode.append((lead, lead.position.z, 6))
                        attachDetail(lead)
                    }
                }
                // Exposed thermal pad (QFN).
                if pkg.thermalPad {
                    let tp = boxNode(width: w * 0.45, height: hh * 0.45, depth: 0.15,
                                     material: material(0x8E8E93, metallic: 0.7,
                                                         roughness: 0.4),
                                     chamfer: 0.15)
                    tp.position = SCNVector3(x, y, z + h / 2 + 0.05)
                    explode.append((tp, tp.position.z, 6))
                    attachDetail(tp)
                }
                // Heat spreader lid + index dot.
                let lid = boxNode(width: w - 1.2, height: hh - 1.2, depth: 0.25,
                                  material: material(0x2C2C2E, metallic: 0.6, roughness: 0.3),
                                  chamfer: 0.2)
                lid.position = SCNVector3(x, y, z + h / 2 + 0.1)
                explode.append((lid, lid.position.z, 6))
                attachDetail(lid)
                let dot = SCNNode(geometry: SCNSphere(radius: 0.45))
                dot.geometry?.firstMaterial = material(0xC0C6CC, metallic: 0.9, roughness: 0.35)
                dot.position = SCNVector3(x - w / 2 + 1.6, y - hh / 2 + 1.6,
                                          z + h / 2 + 0.35)
                attachDetail(dot)
                // Laser-etched marking on the lid.
                if !pkg.marking.isEmpty {
                    let mark = SCNText(string: pkg.marking, extrusionDepth: 0.01)
                    mark.font = NSFont.monospacedSystemFont(ofSize: 0.9, weight: .bold)
                    mark.flatness = 0.05
                    mark.materials = [material(0x6E6E73, roughness: 0.6)]
                    let markNode = SCNNode(geometry: mark)
                    let bb = mark.boundingBox
                    markNode.position = SCNVector3(
                        x - CGFloat((bb.min.x + bb.max.x) / 2),
                        y - CGFloat((bb.min.y + bb.max.y) / 2),
                        z + h / 2 + 0.24)
                    attachDetail(markNode)
                }
            }

            // Passives: metallic end caps on both terminations — but not for
            // electromechanical parts (speaker/button/camera) which get their
            // own geometry below.
            let isSpeaker = lname.contains("speaker") || lname.contains("audio") ||
                            lname.contains("driver") || lname.contains("buzz")
            let isButton = lname.contains("button") || lname.contains("switch") ||
                           lname.contains("tactile") || lname.contains("key")
            let isCamera = lname.contains("camera") || lname.contains("lens") ||
                           lname.contains("imx") || lname.contains("ov2640") ||
                           lname.contains("ov5640") || lname.contains("vision")
            let isElectroMechanical = comp.kind == .passive &&
                (isSpeaker || isButton || isCamera)
            if comp.kind == .passive && comp.zMm >= 0 && !isElectroMechanical {
                let capMat = material(0xD8DDE4, metallic: 0.95, roughness: 0.25)
                let capW: CGFloat = min(1.4, CGFloat(comp.widthMm) * 0.18)
                for s in [-1.0, 1.0] as [CGFloat] {
                    let cap = boxNode(width: capW, height: CGFloat(comp.heightMm) * 0.92,
                                      depth: h * 0.9, material: capMat, chamfer: 0.15)
                    cap.position = SCNVector3(x + s * (CGFloat(comp.widthMm) / 2 - capW / 2 - 0.1),
                                              y, topZ + h / 2)
                    explode.append((cap, cap.position.z, 6))
                    attachDetail(cap)
                }
            }

            // Speaker: cylindrical driver body + domed dust cap.
            if comp.kind == .passive && comp.zMm >= 0 && isSpeaker {
                let bodyMat = material(0x2A2A2E, metallic: 0.3, roughness: 0.5)
                let r = min(CGFloat(comp.widthMm), CGFloat(comp.heightMm)) / 2 - 0.6
                let body = SCNNode(geometry: SCNCylinder(radius: r, height: h))
                body.geometry?.firstMaterial = bodyMat
                body.eulerAngles.x = .pi / 2
                body.position = SCNVector3(x, y, topZ + h / 2)
                explode.append((body, body.position.z, 6))
                attachDetail(body)
                let cap = SCNNode(geometry: SCNCone(topRadius: r * 0.55, bottomRadius: r,
                                                    height: r * 0.5))
                cap.geometry?.firstMaterial = material(0x3A3A3F, metallic: 0.2, roughness: 0.6)
                cap.eulerAngles.x = .pi / 2
                cap.position = SCNVector3(x, y, topZ + h + r * 0.25)
                explode.append((cap, cap.position.z, 6))
                attachDetail(cap)
                // Foam surround ring at the cone edge.
                let surround = SCNNode(geometry: SCNTorus(ringRadius: r * 0.82,
                                                           pipeRadius: 0.4))
                surround.geometry?.firstMaterial =
                    material(0x151517, roughness: 0.95)
                surround.eulerAngles.x = .pi / 2
                surround.position = SCNVector3(x, y, topZ + h + r * 0.28)
                attachDetail(surround)
            }

            // Tactile button / switch: cylindrical body + plunger.
            if comp.kind == .passive && comp.zMm >= 0 && isButton {
                let r = min(CGFloat(comp.widthMm), CGFloat(comp.heightMm)) / 2 - 0.4
                let bodyMat = material(0x1C1C1E, metallic: 0.1, roughness: 0.55)
                let body = SCNNode(geometry: SCNCylinder(radius: r, height: h * 0.8))
                body.geometry?.firstMaterial = bodyMat
                body.eulerAngles.x = .pi / 2
                body.position = SCNVector3(x, y, topZ + h * 0.4)
                explode.append((body, body.position.z, 6))
                attachDetail(body)
                let plunger = SCNNode(geometry: SCNCylinder(radius: r * 0.45, height: h * 0.3))
                plunger.geometry?.firstMaterial =
                    material(0x8E8E93, metallic: 0.6, roughness: 0.35)
                plunger.eulerAngles.x = .pi / 2
                plunger.position = SCNVector3(x, y, topZ + h * 0.95)
                explode.append((plunger, plunger.position.z, 6))
                attachDetail(plunger)
                // Actuator cap with cross-slot on top.
                let act = boxNode(width: r * 1.15, height: r * 1.15, depth: 0.35,
                                  material: material(0x3A3A3F, roughness: 0.5),
                                  chamfer: 0.15)
                act.position = SCNVector3(x, y, topZ + h * 1.1 + 0.15)
                attachDetail(act)
            }

            // Camera module: PCB block + lens barrel + glass element.
            if comp.kind == .passive && comp.zMm >= 0 && isCamera {
                let barrel = SCNNode(geometry: SCNCylinder(radius: 2.2, height: h * 0.9))
                barrel.geometry?.firstMaterial =
                    material(0x1C1C1E, metallic: 0.7, roughness: 0.3)
                barrel.eulerAngles.x = .pi / 2
                barrel.position = SCNVector3(x, y, topZ + h / 2)
                explode.append((barrel, barrel.position.z, 6))
                attachDetail(barrel)
                let lens = SCNNode(geometry: SCNSphere(radius: 1.9))
                lens.geometry?.firstMaterial = material(0x0A84FF, roughness: 0.05,
                                                         transparency: 0.35)
                lens.scale = SCNVector3(1, 0.5, 1)
                lens.position = SCNVector3(x, y, topZ + h + 0.4)
                explode.append((lens, lens.position.z, 6))
                attachDetail(lens)
                // IR-cut filter ring around the lens barrel.
                let irRing = SCNNode(geometry: SCNTorus(ringRadius: 2.0,
                                                         pipeRadius: 0.3))
                irRing.geometry?.firstMaterial =
                    material(0x3A2E1E, metallic: 0.6, roughness: 0.3)
                irRing.eulerAngles.x = .pi / 2
                irRing.position = SCNVector3(x, y, topZ + h + 0.75)
                attachDetail(irRing)
            }

            // Connectors: dark insertion tongue + gold contact pads.
            if comp.kind == .connector && comp.zMm >= 0 {
                let tongue = boxNode(width: CGFloat(comp.widthMm) * 0.55,
                                     height: CGFloat(comp.heightMm) * 0.4,
                                     depth: h * 0.5,
                                     material: material(0x1C1C1E, roughness: 0.6),
                                     chamfer: 0.3)
                tongue.position = SCNVector3(x, y, topZ + h / 2)
                explode.append((tongue, tongue.position.z, 6))
                attachDetail(tongue)
                let padMat = material(0xE8B64C, metallic: 0.9, roughness: 0.25)
                let pads = max(4, Int(comp.widthMm / 2.5))
                for i in 0..<pads {
                    let pad = boxNode(width: 0.7, height: 0.7, depth: 0.3,
                                      material: padMat, chamfer: 0.05)
                    pad.position = SCNVector3(
                        x - CGFloat(comp.widthMm) / 2 + 1.5 + CGFloat(i) * ((CGFloat(comp.widthMm) - 3) / CGFloat(pads - 1)),
                        y - CGFloat(comp.heightMm) / 2 - 0.35, topZ + 0.15)
                    attachDetail(pad)
                }
                // Stamped metal shell rails along both long edges.
                for s in [-1.0, 1.0] as [CGFloat] {
                    let rail = boxNode(width: CGFloat(comp.widthMm) * 0.88,
                                       height: 0.8, depth: h * 0.7,
                                       material: material(0x9AA3AD, metallic: 0.85,
                                                           roughness: 0.3),
                                       chamfer: 0.15)
                    rail.position = SCNVector3(x, y + s * (CGFloat(comp.heightMm) / 2 - 0.4),
                                               topZ + h / 2)
                    attachDetail(rail)
                }
            }

            // Battery: label plate + two metal terminals.
            if comp.kind == .battery && comp.zMm >= 0 {
                let label = boxNode(width: CGFloat(comp.widthMm) - 5,
                                    height: CGFloat(comp.heightMm) - 5,
                                    depth: 0.12,
                                    material: material(0xE8E8EC, roughness: 0.7), chamfer: 0.4)
                label.position = SCNVector3(x, y, topZ + h + 0.06)
                explode.append((label, label.position.z, 6))
                attachDetail(label)
                let termMat = material(0xB9C0C8, metallic: 0.85, roughness: 0.3)
                for s in [-1.0, 1.0] as [CGFloat] {
                    let term = SCNNode(geometry: SCNCylinder(radius: 1.1, height: 0.8))
                    term.geometry?.firstMaterial = termMat
                    term.eulerAngles.x = .pi / 2
                    term.position = SCNVector3(x + s * (CGFloat(comp.widthMm) / 2 - 1.5),
                                               y - CGFloat(comp.heightMm) / 2 - 0.6,
                                               topZ + h + 0.4)
                    explode.append((term, term.position.z, 6))
                    attachDetail(term)
                }
                // Positive terminal nub (the little metal bump on LiPos).
                let nub = SCNNode(geometry: SCNCylinder(radius: 0.55, height: 0.5))
                nub.geometry?.firstMaterial = termMat
                nub.eulerAngles.x = .pi / 2
                nub.position = SCNVector3(x + CGFloat(comp.widthMm) / 2 - 1.5,
                                           y - CGFloat(comp.heightMm) / 2 - 0.6,
                                           topZ + h + 0.75)
                attachDetail(nub)
            }

            // Radio/sensor: shielded metal can on top (sensors only when the
            // part is big enough to plausibly carry one — bare LGA chips don't).
            let canW = min(CGFloat(comp.widthMm), CGFloat(comp.heightMm))
            if comp.zMm >= 0 && !isAntenna &&
               (comp.kind == .radio || (comp.kind == .sensor && canW > 5)) {
                let can = boxNode(width: CGFloat(comp.widthMm) - 1.5,
                                  height: CGFloat(comp.heightMm) - 1.5,
                                  depth: 0.5,
                                  material: material(0x9AA3AD, metallic: 0.8, roughness: 0.35),
                                  chamfer: 0.3)
                can.position = SCNVector3(x, y, topZ + h + 0.25)
                explode.append((can, can.position.z, 6))
                attachDetail(can)
            }

            // --- Fine passive detailing ---

            // Resistor color bands — deterministic palette from the value
            // string so "10k" always renders the same bands.
            let isResistor = comp.kind == .passive && comp.zMm >= 0 &&
                (lname.contains("resistor") || lname.contains(" kohm") ||
                 lname.contains(" ohm") || lname.contains("kω") ||
                 comp.value.range(of: #"\d"#, options: .regularExpression) != nil) &&
                !lname.contains("capacitor") && !lname.contains("inductor") &&
                !lname.contains("led") && !isElectroMechanical &&
                comp.value.range(of: #"[fFuU][aA]?[a-zA-Z]?"#, options: .regularExpression) == nil
            if isResistor {
                let palette: [UInt32] = [0x1A1A1A, 0x6B3A1F, 0xB02A2A, 0xD97A1E,
                                         0xE8C832, 0x2E7D32, 0x2456A6, 0x6B3FA0,
                                         0x8E8E93, 0xF2F2F2]
                var seed = comp.value.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
                for i in 0..<4 {
                    seed = seed &* 1103515245 &+ 12345
                    let band = boxNode(width: 0.15,
                                       height: CGFloat(comp.heightMm) * 0.7,
                                       depth: 0.04,
                                       material: material(palette[abs(seed) % palette.count],
                                                          roughness: 0.7),
                                       chamfer: 0.02)
                    band.position = SCNVector3(
                        x - CGFloat(comp.widthMm) / 2 + 0.45 +
                            CGFloat(i) * (CGFloat(comp.widthMm) - 0.9) / 3,
                        y, topZ + h + 0.02)
                    attachDetail(band)
                }
            }

            // LED: translucent colored dome that glows (feeds camera bloom).
            let isLed = comp.kind == .passive && comp.zMm >= 0 && lname.contains("led")
            if isLed {
                let ledColor: UInt32 = lname.contains("red") ? 0xFF3B30 :
                    lname.contains("green") ? 0x30D158 :
                    lname.contains("blue") ? 0x0A84FF :
                    lname.contains("yellow") || lname.contains("amber") ? 0xFFD60A :
                    lname.contains("uv") || lname.contains("white") ? 0xE8F4FF : 0xFFFFFF
                let dome = SCNNode(geometry: SCNSphere(
                    radius: min(CGFloat(comp.widthMm), CGFloat(comp.heightMm)) * 0.34))
                dome.geometry?.firstMaterial = material(0xF2F2F2, roughness: 0.15,
                                                         transparency: 0.5,
                                                         emissive: ledColor)
                dome.scale = SCNVector3(1, 1, 0.55)
                dome.position = SCNVector3(x, y, topZ + h + 0.12)
                attachDetail(dome)
            }

            // Aluminum electrolytic can: top cap disc + vent cross + base seal.
            let isElectrolytic = comp.kind == .passive && comp.zMm >= 0 &&
                (lname.contains("electrolytic") ||
                 (lname.contains("uf") && !lname.contains("ceramic") &&
                  !lname.contains("mlcc") && CGFloat(comp.heightMm) > 3))
            if isElectrolytic {
                let r = min(CGFloat(comp.widthMm), CGFloat(comp.heightMm)) / 2 - 0.3
                let cap = SCNNode(geometry: SCNCylinder(radius: r * 0.72, height: 0.5))
                cap.geometry?.firstMaterial =
                    material(0xC8CDD4, metallic: 0.85, roughness: 0.35)
                cap.eulerAngles.x = .pi / 2
                cap.position = SCNVector3(x, y, topZ + h + 0.25)
                attachDetail(cap)
                let seal = SCNNode(geometry: SCNTorus(ringRadius: r * 0.8,
                                                       pipeRadius: 0.2))
                seal.geometry?.firstMaterial = material(0x1C1C1E, roughness: 0.9)
                seal.eulerAngles.x = .pi / 2
                seal.position = SCNVector3(x, y, topZ + h * 0.4)
                attachDetail(seal)
            }

            // Inductor: exposed winding torus on top of the molded body.
            let isInductor = comp.kind == .passive && comp.zMm >= 0 &&
                (lname.contains("inductor") || lname.contains(" coil") ||
                 lname.contains("uh") || lname.contains("mh")) &&
                !lname.contains("speaker")
            if isInductor {
                let r = min(CGFloat(comp.widthMm), CGFloat(comp.heightMm)) * 0.36
                let wind = SCNNode(geometry: SCNTorus(ringRadius: r,
                                                      pipeRadius: 0.35))
                wind.geometry?.firstMaterial =
                    material(0xB87333, metallic: 0.8, roughness: 0.4)
                wind.eulerAngles.x = .pi / 2
                wind.position = SCNVector3(x, y, topZ + h + 0.3)
                attachDetail(wind)
            }

            // Crystal / oscillator: oval metal can, domed lid, seam ring.
            let isCrystal = comp.kind == .passive && comp.zMm >= 0 &&
                (lname.contains("crystal") || lname.contains("xtal") ||
                 lname.contains("oscillator") || lname.contains("resonator")) &&
                !isElectroMechanical
            if isCrystal {
                let r = min(CGFloat(comp.widthMm), CGFloat(comp.heightMm)) / 2 - 0.4
                let can = SCNNode(geometry: SCNCylinder(radius: r, height: h * 0.75))
                can.geometry?.firstMaterial =
                    material(0xB9C0C8, metallic: 0.9, roughness: 0.3)
                can.scale = SCNVector3(0.72, 1, 1)   // oval HC-49/SMD footprint
                can.eulerAngles.x = .pi / 2
                can.position = SCNVector3(x, y, topZ + h * 0.4)
                explode.append((can, can.position.z, 6))
                attachDetail(can)
                let lid = SCNNode(geometry: SCNSphere(radius: r * 0.92))
                lid.geometry?.firstMaterial =
                    material(0xC8CDD4, metallic: 0.85, roughness: 0.25)
                lid.scale = SCNVector3(0.7, 1, 0.35)
                lid.position = SCNVector3(x, y, topZ + h * 0.78)
                attachDetail(lid)
                let seam = SCNNode(geometry: SCNTorus(ringRadius: r * 0.8,
                                                       pipeRadius: 0.12))
                seam.geometry?.firstMaterial = material(0x6E6E73, roughness: 0.6)
                seam.eulerAngles.x = .pi / 2
                seam.position = SCNVector3(x, y, topZ + h * 0.72)
                attachDetail(seam)
            }

            // RF module (ESP32/nRF52/STM32WLE/Pico style): big shield can,
            // castellated edge pads, and a PCB-antenna keepout zone.
            let isModule = comp.zMm >= 0 &&
                (lname.contains("esp32") || lname.contains("nrf52") ||
                 lname.contains("nrf53") || lname.contains("stm32wle") ||
                 lname.contains("stm32wb") || lname.contains("pico") ||
                 lname.contains("module") || lname.contains("stamp"))
            if isModule && comp.kind != .connector && comp.kind != .battery {
                let canMat = material(0x9AA3AD, metallic: 0.85, roughness: 0.3)
                let canW = CGFloat(comp.widthMm) * 0.68
                let canH = CGFloat(comp.heightMm) * 0.62
                let can = boxNode(width: canW, height: canH, depth: 0.7,
                                  material: canMat, chamfer: 0.5)
                can.position = SCNVector3(x - CGFloat(comp.widthMm) * 0.08,
                                          y, topZ + h + 0.35)
                explode.append((can, can.position.z, 6))
                attachDetail(can)
                // Laser-etched module marking on the can.
                if !pkg.marking.isEmpty {
                    let mk = SCNText(string: pkg.marking, extrusionDepth: 0.01)
                    mk.font = NSFont.monospacedSystemFont(ofSize: 1.0, weight: .bold)
                    mk.flatness = 0.05
                    mk.materials = [material(0x4A4A4F, roughness: 0.6)]
                    let mkNode = SCNNode(geometry: mk)
                    let bb = mk.boundingBox
                    mkNode.position = SCNVector3(
                        x - CGFloat(comp.widthMm) * 0.08 - CGFloat((bb.min.x + bb.max.x) / 2),
                        y - CGFloat((bb.min.y + bb.max.y) / 2),
                        topZ + h + 0.72)
                    attachDetail(mkNode)
                }
                // Castellated half-hole pads along the bottom edge.
                let castMat = material(0xC0C6CC, metallic: 0.9, roughness: 0.35)
                let nCast = max(6, Int(CGFloat(comp.widthMm) / 2.5))
                for i in 0..<nCast {
                    let c = boxNode(width: 0.9, height: 1.1, depth: 0.12,
                                    material: castMat, chamfer: 0.05)
                    c.position = SCNVector3(
                        x - CGFloat(comp.widthMm) / 2 + 2 +
                            CGFloat(i) * (CGFloat(comp.widthMm) - 4) / CGFloat(nCast - 1),
                        y + CGFloat(comp.heightMm) / 2 + 0.3, topZ + 0.06)
                    attachDetail(c)
                }
                // PCB antenna zone: green solder-mask rectangle at +X end.
                let ant = boxNode(width: CGFloat(comp.widthMm) * 0.22,
                                  height: CGFloat(comp.heightMm) * 0.7,
                                  depth: 0.05,
                                  material: material(0x0B5332, roughness: 0.6),
                                  chamfer: 0.2)
                ant.position = SCNVector3(x + CGFloat(comp.widthMm) * 0.36,
                                          y, topZ + 0.03)
                attachDetail(ant)
            }

            // USB-C receptacle: shielded shell, dark cavity, CC + A5/B5 pads.
            let isUSBC = comp.kind == .connector && comp.zMm >= 0 &&
                (lname.contains("usb-c") || lname.contains("usb c") ||
                 lname.contains("type-c") || lname.contains("usbc"))
            if isUSBC {
                let shell = boxNode(width: CGFloat(comp.widthMm) * 0.8,
                                    height: CGFloat(comp.heightMm) * 0.7,
                                    depth: h * 0.75,
                                    material: material(0xC8CDD4, metallic: 0.9,
                                                        roughness: 0.25),
                                    chamfer: 0.4)
                shell.position = SCNVector3(x, y, topZ + h / 2)
                explode.append((shell, shell.position.z, 6))
                attachDetail(shell)
                let cavity = boxNode(width: CGFloat(comp.widthMm) * 0.55,
                                     height: CGFloat(comp.heightMm) * 0.45,
                                     depth: h * 0.4,
                                     material: material(0x101014, roughness: 0.8),
                                     chamfer: 0.2)
                cavity.position = SCNVector3(x, y - CGFloat(comp.heightMm) * 0.1,
                                             topZ + h * 0.7)
                attachDetail(cavity)
            }

            // Coin cell (CR2032 etc.): flat steel can, crimped rim, top print.
            let isCoinCell = comp.kind == .battery && comp.zMm >= 0 &&
                (lname.contains("cr20") || lname.contains("cr16") ||
                 lname.contains("cr12") || lname.contains("coin"))
            if isCoinCell {
                let r = min(CGFloat(comp.widthMm), CGFloat(comp.heightMm)) / 2 - 0.5
                let can = SCNNode(geometry: SCNCylinder(radius: r, height: h * 0.55))
                can.geometry?.firstMaterial =
                    material(0xB9C0C8, metallic: 0.85, roughness: 0.35)
                can.eulerAngles.x = .pi / 2
                can.position = SCNVector3(x, y, topZ + h * 0.3)
                explode.append((can, can.position.z, 6))
                attachDetail(can)
                let rim = SCNNode(geometry: SCNTorus(ringRadius: r * 0.92,
                                                      pipeRadius: 0.28))
                rim.geometry?.firstMaterial =
                    material(0x8E8E93, metallic: 0.8, roughness: 0.4)
                rim.eulerAngles.x = .pi / 2
                rim.position = SCNVector3(x, y, topZ + h * 0.55)
                attachDetail(rim)
                let print = SCNText(string: comp.value.isEmpty ? "CR2032" : comp.value,
                                    extrusionDepth: 0.01)
                print.font = NSFont.monospacedSystemFont(ofSize: 1.0, weight: .bold)
                print.flatness = 0.05
                print.materials = [material(0x3A3A3F, roughness: 0.7)]
                let printNode = SCNNode(geometry: print)
                let bb = print.boundingBox
                printNode.position = SCNVector3(
                    x - CGFloat((bb.min.x + bb.max.x) / 2),
                    y - CGFloat((bb.min.y + bb.max.y) / 2),
                    topZ + h * 0.62)
                attachDetail(printNode)
            }

            // Fuse: ceramic cylinder body, metal end caps, rating band.
            let isFuse = comp.kind == .passive && comp.zMm >= 0 &&
                lname.contains("fuse") && !isElectroMechanical
            if isFuse {
                let r = min(CGFloat(comp.widthMm), CGFloat(comp.heightMm)) / 2 - 0.3
                let body = SCNNode(geometry: SCNCylinder(radius: r, height: h * 0.7))
                body.geometry?.firstMaterial =
                    material(0xD8DDE4, roughness: 0.55)
                body.eulerAngles.x = .pi / 2
                body.position = SCNVector3(x, y, topZ + h * 0.35)
                explode.append((body, body.position.z, 6))
                attachDetail(body)
                let capMat = material(0xC0C6CC, metallic: 0.9, roughness: 0.3)
                for s in [-1.0, 1.0] as [CGFloat] {
                    let cap = SCNNode(geometry: SCNCylinder(radius: r * 0.85,
                                                             height: h * 0.18))
                    cap.geometry?.firstMaterial = capMat
                    cap.eulerAngles.x = .pi / 2
                    cap.position = SCNVector3(x + s * (CGFloat(comp.widthMm) / 2 - h * 0.09 - 0.2),
                                              y, topZ + h * 0.35)
                    attachDetail(cap)
                }
            }

            // Piezo disc/buzzer element: thin ceramic disc + contact dot.
            let isPiezo = comp.kind == .passive && comp.zMm >= 0 &&
                lname.contains("piezo") && !isSpeaker && !isElectroMechanical
            if isPiezo {
                let r = min(CGFloat(comp.widthMm), CGFloat(comp.heightMm)) / 2 - 0.3
                let disc = SCNNode(geometry: SCNCylinder(radius: r, height: 0.5))
                disc.geometry?.firstMaterial =
                    material(0xC7B9A0, roughness: 0.6)
                disc.eulerAngles.x = .pi / 2
                disc.position = SCNVector3(x, y, topZ + h + 0.25)
                explode.append((disc, disc.position.z, 6))
                attachDetail(disc)
                let dot = SCNNode(geometry: SCNSphere(radius: 0.5))
                dot.geometry?.firstMaterial =
                    material(0x8E8E93, metallic: 0.8, roughness: 0.3)
                dot.position = SCNVector3(x, y, topZ + h + 0.55)
                attachDetail(dot)
            }

            // Silkscreen reference designator beside the part.
            let refText = SCNText(string: comp.reference, extrusionDepth: 0.02)
            refText.font = NSFont.monospacedSystemFont(ofSize: 1.7, weight: .bold)
            refText.flatness = 0.05
            refText.materials = [material(0xF5F5F7, roughness: 0.9)]
            let refNode = SCNNode(geometry: refText)
            refNode.position = SCNVector3(
                x + CGFloat(comp.widthMm) / 2 + 2.0,
                y - CGFloat(comp.heightMm) / 2 + 0.8,
                topZ + 0.06)
            attachDetail(refNode)
            // Capture main processor node for die-level LOD view
            if comp.kind == .ic && coord.mainChipNode == nil &&
               !comp.name.localizedCaseInsensitiveContains("4056") &&
               !comp.name.localizedCaseInsensitiveContains("regulator") {
                coord.mainChipNode = node
            }

            // Display: thin glass sheet + slim bezel frame + FPC tail.
            if comp.kind == .display {
                let dir: CGFloat = comp.zMm < 0 ? -1 : 1
                // Glass sheet — nearly 2D, covers most of the panel face.
                let glass = SCNNode(geometry: SCNBox(width: comp.widthMm - 1.5,
                                                      height: comp.heightMm - 1.5,
                                                      length: 0.15, chamferRadius: 0.4))
                glass.geometry?.firstMaterial = material(0x08080A, roughness: 0.35,
                                                          transparency: 0.96)
                glass.geometry?.firstMaterial?.emission.contents =
                    NSColor(srgbRed: 0.05, green: 0.10, blue: 0.22, alpha: 1)
                glass.geometry?.firstMaterial?.emission.intensity = 0.6
                let gz = z + dir * (h / 2 + 0.08)
                glass.position = SCNVector3(x, y, gz)
                explode.append((glass, glass.position.z, 18))
                attachDetail(glass)
                // Bezel: 4 slim dark rails framing the glass.
                let bezMat = material(0x101014, roughness: 0.5)
                let bw = CGFloat(comp.widthMm), bh = CGFloat(comp.heightMm)
                let rails: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                    (bw, 1.0, 0, bh / 2 - 0.5), (bw, 1.0, 0, -bh / 2 + 0.5),
                    (1.0, bh - 2.0, bw / 2 - 0.5, 0), (1.0, bh - 2.0, -bw / 2 + 0.5, 0),
                ]
                for (rw, rh, rx, ry) in rails {
                    let rail = boxNode(width: rw, height: rh, depth: 0.3,
                                       material: bezMat, chamfer: 0.15)
                    rail.position = SCNVector3(x + rx, y + ry, gz)
                    explode.append((rail, rail.position.z, 18))
                    attachDetail(rail)
                }
                // FPC tail: amber flex cable exiting the bottom edge.
                let tailLen = min(14.0, bh * 0.4)
                let tail = boxNode(width: 6, height: tailLen, depth: 0.12,
                                   material: material(0xB97A2E, roughness: 0.7),
                                   chamfer: 0.05)
                tail.position = SCNVector3(x - bw * 0.2, y - bh / 2 - tailLen / 2 + 0.5,
                                           z + dir * (h / 2 + 0.06))
                explode.append((tail, tail.position.z, 18))
                attachDetail(tail)
            }
        }
    }

    /// Translucent glass-blue housing shell (walls + bezel ring + bottom slab).
    private func buildEnclosure(_ p: HardwareProject, into scene: SCNScene, coord: Coordinator) -> SCNNode {
        let enc = p.enclosure
        let root = SCNNode()
        root.name = "enclosure"
        let shellMat = material(0x3E4E5E, metallic: 0.1, roughness: 0.35,
                                transparency: 1.0)  // Opaque, neutral gray — no glow
        coord.shellMaterial = shellMat

        // Enclosure local frame: X width, Y height, Z depth, centered on PCB.
        let W = enc.widthMm, H = enc.heightMm, D = enc.depthMm
        let wall = max(0.4, enc.wallMm)
        let hw = W / 2, hh = H / 2
        let z0 = -D / 2   // bottom

        func addBox(_ cx: CGFloat, _ cy: CGFloat, _ cz: CGFloat,
                    _ sx: CGFloat, _ sy: CGFloat, _ sz: CGFloat,
                    _ mat: SCNMaterial) {
            let n = boxNode(width: sx, height: sy, depth: sz, material: mat,
                            chamfer: enc.cornerRadiusMm)
            n.position = SCNVector3(cx, cy, cz)
            root.addChildNode(n)
        }

        // Bottom slab.
        addBox(0, 0, z0 + wall / 2, W, H, wall, shellMat)
        // Four walls.
        let wallH = D - 2 * wall
        let wallCY = z0 + wall + wallH / 2
        addBox(0, -hh + wall / 2, wallCY, W, wall, wallH, shellMat)
        addBox(0,  hh - wall / 2, wallCY, W, wall, wallH, shellMat)
        addBox(-hw + wall / 2, 0, wallCY, wall, H - 2 * wall, wallH, shellMat)
        addBox( hw - wall / 2, 0, wallCY, wall, H - 2 * wall, wallH, shellMat)
        // Top bezel ring around the screen opening.
        let topZ = z0 + D - wall / 2
        let openW = W - 2 * enc.bezelMm, openH = H - 2 * enc.bezelMm
        let ox0 = -openW / 2, ox1 = openW / 2, oy0 = -openH / 2, oy1 = openH / 2
        addBox(0, (oy1 + hh) / 2, topZ, W, hh - oy1, wall, shellMat)
        addBox(0, (oy0 - hh) / 2, topZ, W, oy0 + hh, wall, shellMat)
        addBox((ox1 + hw) / 2, 0, topZ, hw - ox1, openH, wall, shellMat)
        addBox((ox0 - hw) / 2, 0, topZ, ox0 + hw, openH, wall, shellMat)

        // Internal snap-fit bosses + PCB alignment pins (4 corners).
        let bossMat = material(0xD8DDE4, metallic: 0.0, roughness: 0.7)
        let pinMat = material(0xC8CDD4, metallic: 0.6, roughness: 0.4)
        for sx in [-1.0, 1.0] {
            for sy in [-1.0, 1.0] {
                let bx = sx * (hw - wall - 2.5), by = sy * (hh - wall - 2.5)
                // Brass heat-set insert boss
                let boss = SCNNode(geometry: SCNCylinder(radius: 1.6, height: wallH * 0.7))
                boss.geometry?.firstMaterial = bossMat
                boss.eulerAngles.x = .pi / 2
                boss.position = SCNVector3(bx, by, wallCY)
                root.addChildNode(boss)
                // Steel PCB alignment pin
                let pin = SCNNode(geometry: SCNCylinder(radius: 0.7, height: D - 2 * wall))
                pin.geometry?.firstMaterial = pinMat
                pin.eulerAngles.x = .pi / 2
                pin.position = SCNVector3(sx * (hw - wall - 1.2),
                                          sy * (hh - wall - 1.2), wallCY)
                root.addChildNode(pin)
            }
        }
        // Snap-fit clip on one side wall.
        let clip = boxNode(width: 6, height: 2.5, depth: 3,
                           material: material(0xB9C2CC, roughness: 0.8), chamfer: 0.5)
        clip.position = SCNVector3(hw - wall - 1, 0, wallCY + wallH * 0.25)
        root.addChildNode(clip)

        // Parametric exterior features: side button plungers, speaker grille, camera ring.
        let feat = MechanicalAnalysis.housingFeatures(p)
        let darkMat = material(0x2A2D33, metallic: 0.4, roughness: 0.5)
        for i in 0..<feat.buttons {
            let by = (CGFloat(i) - CGFloat(feat.buttons - 1) / 2) * 12
            let btn = boxNode(width: 2.2, height: 7, depth: 3.5,
                              material: darkMat, chamfer: 1.0)
            btn.position = SCNVector3(hw + 1.0, by, 0)
            root.addChildNode(btn)
        }
        if feat.speaker {
            // Grille: 3x3 dot matrix on rear face (-Y edge)
            for gx in -1...1 {
                for gy in -1...1 {
                    let hole = SCNNode(geometry: SCNSphere(radius: 0.9))
                    hole.geometry?.firstMaterial = darkMat
                    hole.scale = SCNVector3(1, 0.4, 1)
                    hole.position = SCNVector3(CGFloat(gx) * 3.5, -hh - 0.4, CGFloat(gy) * 4 - 4)
                    root.addChildNode(hole)
                }
            }
        }
        if feat.camera {
            let cam = SCNNode(geometry: SCNCylinder(radius: 3.2, height: 1.6))
            cam.geometry?.firstMaterial = material(0x1A1D24, metallic: 0.7, roughness: 0.2)
            cam.eulerAngles.x = .pi / 2
            cam.position = SCNVector3(-hw * 0.55, hh + 0.8, 0)
            root.addChildNode(cam)
            let glass = SCNNode(geometry: SCNCylinder(radius: 2.0, height: 1.8))
            glass.geometry?.firstMaterial = material(0x0A84FF, roughness: 0.1,
                                                      transparency: 0.6)
            glass.eulerAngles.x = .pi / 2
            glass.position = cam.position
            root.addChildNode(glass)
        }

        // The shell surrounds the whole device and is opaque — exclude it
        // (and its children) from hit-testing so clicks reach components.
        root.categoryBitMask = 0
        root.enumerateChildNodes { child, _ in child.categoryBitMask = 0 }

        scene.rootNode.addChildNode(root)

        return root
    }
}

/// A neon packet riding a routed trace during live board simulation.
/// `pts`/`cum` are scene-space waypoints with cumulative arc lengths so the
/// packet can be positioned by distance-along-path each frame.
struct EnergyPulse {
    let node: SCNNode
    let pts: [SCNVector3]
    let cum: [Float]
    let total: Float
    let speed: Float   // mm per second
    let phase: Float   // starting distance offset along the path
}

extension SCNNode {
    /// Convenience light factory.
    static func light() -> SCNNode {
        let n = SCNNode()
        n.light = SCNLight()
        return n
    }
    static func lightAmbient(intensity: CGFloat) -> SCNNode {
        let n = SCNNode()
        n.light = SCNLight()
        n.light?.type = .ambient
        n.light?.intensity = intensity
        return n
    }
}

// MARK: - Color helper

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
