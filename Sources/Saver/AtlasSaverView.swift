import AppKit
import ScreenSaver

@objc(AtlasSaverView)
final class AtlasSaverView: ScreenSaverView {
    private(set) var canvas: AtlasView?
    private var active = false
    private var idlePreview = false
    private var configurationWindow: NSWindow?
    private var lastSave = 0.0
    private var activity = 0.0
    private static weak var writer: AtlasSaverView?
    private lazy var poster: NSImage? = Bundle(for: AtlasSaverView.self).url(forResource: "Atlas-Poster",withExtension: "png").flatMap(NSImage.init(contentsOf:))
    var animationFrameCount: Int { canvas?.renderer.frameCount ?? 0 }

    override init?(frame: NSRect,isPreview: Bool) { super.init(frame: frame,isPreview: isPreview); prepare() }
    required init?(coder: NSCoder) { super.init(coder: coder); prepare() }
    private func prepare() {
        animationTimeInterval = 1.0/30; wantsLayer = true; layer?.backgroundColor = NSColor.black.cgColor
        do {
            let defaults = AtlasSettings.defaults
            let cursor = try AtlasJourneyCursor.load(from: defaults,prefix: "saver.")
            let renderer = try AtlasRenderer(seed: cursor.seed,elapsed: cursor.elapsed,shapeElapsed: cursor.shapeElapsed)
            let canvas = AtlasView(frame: bounds,renderer: renderer)
            canvas.externallyDriven = true
            canvas.setPlaybackSuspended(true,immediate: true)
            canvas.cadenceChanged = { [weak self,weak canvas] in
                guard let self, self.active, let canvas else { return }
                let interval = canvas.nextFrameInterval
                if abs(self.animationTimeInterval-interval)>0.001 { self.animationTimeInterval = interval }
            }
            canvas.failureHandler = { [weak self] error in
                guard let self else { return }
                self.stopAnimation()
                let label = NSTextField(wrappingLabelWithString: "Vykreslování bylo zastaveno. \(error.localizedDescription)")
                label.textColor = .white; label.frame = self.bounds.insetBy(dx: 24,dy: 24)
                label.autoresizingMask = [.width,.height]; self.addSubview(label)
            }
            canvas.isPaused = true; canvas.autoresizingMask = [.width,.height]
            addSubview(canvas); self.canvas = canvas
        } catch {
            let label = NSTextField(wrappingLabelWithString: "Kresbu nelze spustit. \(error.localizedDescription)")
            label.textColor = .white; label.frame = bounds.insetBy(dx: 24,dy: 24)
            label.autoresizingMask = [.width,.height]; addSubview(label)
        }
    }
    override func startAnimation() {
        requestIdlePreview(false); canvas?.applySettings(.load())
        guard !active else { return }
        animationTimeInterval = canvas?.nextFrameInterval ?? 1.0/30
        super.startAnimation(); active = true
        canvas?.setPlaybackSuspended(false,immediate: true)
        canvas?.animationPaused = false; canvas?.isPaused = true; canvas?.resetTiming()
        canvas?.redrawAppearance()
        if !isPreview && (Self.writer == nil || ProcessInfo.processInfo.systemUptime-(Self.writer?.activity ?? 0)>2) { Self.writer = self }
    }
    override func stopAnimation() {
        if active { saveJourney() }
        active = false; canvas?.animationPaused = true
        canvas?.setPlaybackSuspended(true,immediate: true)
        if Self.writer === self { Self.writer = nil }
        super.stopAnimation()
    }
    override func animateOneFrame() {
        guard active else { return }
        canvas?.draw(); activity = ProcessInfo.processInfo.systemUptime
        if !isPreview && (Self.writer == nil || activity-(Self.writer?.activity ?? 0)>2) { Self.writer = self }
        if activity-lastSave>20 { saveJourney() }
    }
    private func saveJourney() {
        guard !isPreview,Self.writer === self,let renderer = canvas?.renderer,renderer.frameCount>0 else { return }
        guard renderer.renderFailure == nil else { return }
        renderer.completedCursor.save(prefix: "saver.")
        lastSave = ProcessInfo.processInfo.systemUptime
    }
    func requestIdlePreview(_ requested: Bool) {
        idlePreview = requested; canvas?.isHidden = requested && !active; needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill(); bounds.fill()
        guard idlePreview && !active,let poster,poster.size.width>0,poster.size.height>0 else { return }
        let scale = min(bounds.width/poster.size.width,bounds.height/poster.size.height)
        let size = NSSize(width: poster.size.width*scale,height: poster.size.height*scale)
        poster.draw(in: NSRect(x: (bounds.width-size.width)/2,y: (bounds.height-size.height)/2,width: size.width,height: size.height))
    }
    override var hasConfigureSheet: Bool { true }
    override var configureSheet: NSWindow? {
        let options = AtlasOptionsController(apply: { [weak self] settings in self?.canvas?.applySettings(settings) },done: { [weak self] in
            guard let sheet = self?.configurationWindow else { return }
            sheet.sheetParent?.endSheet(sheet); sheet.orderOut(nil)
        })
        let sheet = NSWindow(contentViewController: options); sheet.title = "Atlas · Vzhled kresby"
        sheet.styleMask = [.titled,.closable]; sheet.isReleasedWhenClosed = false
        configurationWindow = sheet; return sheet
    }
}
