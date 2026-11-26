import MetalKit
import SwiftUI

/// Hosts the renderer's `MTKView` in SwiftUI. The renderer decides when the view redraws.
struct PanoramaView: NSViewRepresentable {
    let renderer: MetalPanoramaRenderer

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero)
        renderer.attach(to: view)
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityIdentifier("panorama")
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {}
}
