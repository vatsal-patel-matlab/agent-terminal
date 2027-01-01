import AgentCore
import AppKit

/// Shows one agent status. Only Working keeps moving, so movement always means "busy".
/// Clicks pass through to the tab or header underneath.
@MainActor
final class StatusIconView: NSView, Themed {
    static let size: CGFloat = 16

    private var status: AgentStatus = .noAgent
    private var barLayers: [CAShapeLayer] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func update(_ status: AgentStatus) {
        guard status != self.status else { return }
        self.status = status
        setAccessibilityLabel(status.displayText)
        isHidden = status == .noAgent
        rebuild()
        if status == .done {
            drawTick()
        }
    }

    func applyTheme() { rebuild() }

    /// Layers lose their animations when the view leaves the window.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebuild()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        rebuild()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    private var allowsMotion: Bool {
        window != nil && Motion.isAllowed
    }

    private func rebuild() {
        barLayers.forEach { $0.removeFromSuperlayer() }
        barLayers = []
        guard let mark = StatusMark(status) else { return }
        let scale = Self.size / StatusMark.gridSize
        barLayers = mark.bars.map { path in
            let bar = CAShapeLayer()
            bar.path = path
            bar.strokeColor = mark.color.cgColor
            bar.fillColor = nil
            bar.lineWidth = StatusMark.barWidth
            bar.lineCap = .round
            bar.lineJoin = .round
            bar.contentsScale = window?.backingScaleFactor ?? 2
            bar.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
            layer?.addSublayer(bar)
            return bar
        }
        if status == .working, allowsMotion {
            startWave()
        }
    }

    private func startWave() {
        let low = StatusMark.wave(heights: [2, 2, 2])
        let high = StatusMark.wave(heights: [10, 10, 10])
        for (index, bar) in barLayers.enumerated() {
            let wave = CABasicAnimation(keyPath: "path")
            wave.fromValue = low[index]
            wave.toValue = high[index]
            wave.duration = 0.55
            wave.autoreverses = true
            wave.repeatCount = .infinity
            wave.timeOffset = Double(index) * 0.25
            wave.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(wave, forKey: "wave")
        }
    }

    private func drawTick() {
        guard allowsMotion else { return }
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.duration = 0.3
        draw.timingFunction = CAMediaTimingFunction(name: .easeOut)
        barLayers.forEach { $0.add(draw, forKey: "draw") }
    }
}
