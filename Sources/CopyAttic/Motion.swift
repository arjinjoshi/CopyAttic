import AppKit
import SwiftUI

/// Short, quiet movements. All of them stop when Reduce Motion is switched on.
@MainActor
enum Motion {
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static let list = Animation.snappy(duration: 0.26)
    static let quick = Animation.snappy(duration: 0.18)

    static func run(_ animation: Animation = Motion.list, _ change: () -> Void) {
        if isReduced { change() } else { withAnimation(animation, change) }
    }
}

/// Holds the glass and draws a rounded shadow around it. The shadow macOS draws is square for glass windows.
final class ShadowView: NSView {
    static let margin = 44.0
    private let radius: CGFloat
    private let shade = CALayer()
    private let hole = CAShapeLayer()

    init(around content: NSView, radius: CGFloat) {
        self.radius = radius
        super.init(frame: .zero)
        wantsLayer = true
        shade.shadowColor = NSColor.black.cgColor
        shade.shadowOpacity = 0.34
        shade.shadowRadius = 17
        shade.shadowOffset = CGSize(width: 0, height: -9)
        // Glass is see-through, so the shadow is cut away underneath it.
        hole.fillRule = .evenOdd
        shade.mask = hole
        layer?.addSublayer(shade)
        content.autoresizingMask = [.width, .height]
        addSubview(content)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        let inner = bounds.insetBy(dx: Self.margin, dy: Self.margin)
        subviews.first?.frame = inner
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let shape = CGPath(roundedRect: inner, cornerWidth: radius, cornerHeight: radius, transform: nil)
        shade.frame = bounds
        shade.shadowPath = shape
        let outside = CGMutablePath()
        outside.addRect(bounds)
        outside.addPath(shape)
        hole.frame = bounds
        hole.path = outside
        CATransaction.commit()
    }
}
