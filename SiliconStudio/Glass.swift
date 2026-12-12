// Glass.swift  — SiliconStudio glass (transparent + blurred) effect
import SwiftUI
import AppKit
import SceneKit

// MARK: - 1. Blur view (blurs whatever is behind the window)
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground
    var blending: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blending
        v.state = .active                 // keep blur on when window is inactive
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.blendingMode = blending
    }
}

// MARK: - 2. Makes the window itself see-through (required, or the blur shows nothing)
struct WindowAccessor: NSViewRepresentable {
    var configure: (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { configure(w) } }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

extension View {
    /// Call once on the root view.
    func glassWindow() -> some View {
        self.background(
            WindowAccessor { w in
                w.isOpaque = false
                w.backgroundColor = .clear
                w.titlebarAppearsTransparent = true
                w.titleVisibility = .hidden
                w.styleMask.insert(.fullSizeContentView)
                w.isMovableByWindowBackground = true
            }
        )
    }

    /// Glass panel: blur + translucent fill + thin light edge.
    func glass(radius: CGFloat = 16,
               material: Material = .ultraThinMaterial) -> some View {
        self
            .background(material, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            )
    }

    /// Glass for full-height panes (sidebar / inspector), no rounded corners.
    func glassPane(material: Material = .ultraThinMaterial) -> some View {
        self
            .scrollContentBackground(.hidden)   // removes List/Form solid background
            .background(material)
    }
}

// MARK: - 3. Transparent SceneKit viewport
extension SCNView {
    func makeGlassTransparent() {
        backgroundColor = .clear
        layer?.isOpaque = false
        scene?.background.contents = NSColor.clear
    }
}
