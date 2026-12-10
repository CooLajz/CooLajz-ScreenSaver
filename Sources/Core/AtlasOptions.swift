import AppKit

/// Shared controls for the companion app, legacy saver and extension host.
final class AtlasOptionsController: NSViewController {
    private let apply: (AtlasSettings) -> Void
    private let done: (() -> Void)?
    private var labels: [Int:NSTextField] = [:]
    private var sliders: [Int:NSSlider] = [:]
    private var settings = AtlasSettings.load()
    private var storageWarning: NSTextField?
    private var clockSwitch: NSSwitch?
    private var christmasSwitch: NSSwitch?
    private var batteryPopup: NSPopUpButton?
    private var adapterPopup: NSPopUpButton?
    private var clockDetails: NSStackView?
    private var rightColumn: NSStackView?
    private let titles = ["Rychlost","Délka tvaru","Doznívání","Světelnost","Síla čáry","Záře","Nejdříve","Nejpozději","Jak dlouho"]
    private var values: [Double] {
        [settings.speedControlValue,settings.shapeDuration,settings.trail,settings.luminosity,settings.lineWidth,settings.glow,
         settings.clock.earliest,settings.clock.latest,settings.clock.duration]
    }
    init(apply: @escaping (AtlasSettings) -> Void,done: (() -> Void)? = nil) {
        self.apply = apply; self.done = done
        super.init(nibName: nil,bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) není podporováno") }
    override func loadView() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0,y: 0,width: 900,height: 800)
        let width = min(724,max(520,screen.width-40))
        let padding: CGFloat = 24
        let gap: CGFloat = 36
        let contentWidth = floor(width-2*padding)
        let columnWidth = floor((contentWidth-gap)/2)

        let picture = verticalStack(spacing: 16,views: [
            section("Pohyb",views: [slider(0,width: columnWidth),slider(1,width: columnWidth)]),
            section("Vlákna a stopy",views: [slider(4,width: columnWidth),slider(2,width: columnWidth)]),
            section("Světlo",views: [slider(3,width: columnWidth),slider(5,width: columnWidth)])
        ])
        let battery = powerChoice("Při napájení z baterie",width: columnWidth,action: #selector(changeBatteryMode(_:)))
        let adapter = powerChoice("Při napájení ze zdroje",width: columnWidth,action: #selector(changeAdapterMode(_:)))
        batteryPopup = battery.popup
        adapterPopup = adapter.popup
        let power = section("Napájení",views: [battery.row,adapter.row,
            note("Hodiny na baterii ožívají při změně minuty a při teleportu. Ze zdroje se vlákna pohybují při 30 FPS.",width: columnWidth)])

        let clock = toggle("Zobrazovat hodiny",width: columnWidth,action: #selector(toggleClock(_:)))
        clockSwitch = clock.control
        let details = verticalStack(spacing: 8,views: [
            note("Náhodný odstup a délka občasného zobrazení hodin.",width: columnWidth),
            slider(6,width: columnWidth,compact: true),
            slider(7,width: columnWidth,compact: true),
            slider(8,width: columnWidth,compact: true)
        ])
        clockDetails = details
        let holidays = toggle("Svátky",width: columnWidth,action: #selector(toggleChristmas(_:)))
        christmasSwitch = holidays.control
        let sidebar = verticalStack(spacing: 12,views: [power,separator(columnWidth),clock.row,details,separator(columnWidth),
            holidays.row,note("Advent a Vánoce (1.–30. prosince), náhodně po 12–18 minutách. Ruční ukázka je v nabídce Kresba.",width: columnWidth)])
        rightColumn = sidebar
        let columns = placeSideBySide(picture,sidebar,gap: gap)

        let warning = note("",width: contentWidth)
        warning.textColor = .systemOrange
        storageWarning = warning
        let header = NSTextField(labelWithString: "Nastavení")
        header.font = .systemFont(ofSize: 20,weight: .semibold)
        let content = verticalStack(spacing: 18,views: [header,warning,columns])

        view = NSView(frame: NSRect(x: 0,y: 0,width: width,height: 520))
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor,constant: padding),
            content.topAnchor.constraint(equalTo: view.topAnchor,constant: 20),
            content.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor,constant: -padding)
        ])
        if done != nil {
            let line = NSBox()
            line.boxType = .separator
            let button = NSButton(title: "Hotovo",target: self,action: #selector(finish))
            button.keyEquivalent = "\r"
            for control in [line,button] {
                control.translatesAutoresizingMaskIntoConstraints = false
                view.addSubview(control)
            }
            NSLayoutConstraint.activate([
                content.bottomAnchor.constraint(lessThanOrEqualTo: line.topAnchor,constant: -20),
                line.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                line.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                line.heightAnchor.constraint(equalToConstant: 1),
                button.topAnchor.constraint(equalTo: line.bottomAnchor,constant: 13),
                button.trailingAnchor.constraint(equalTo: view.trailingAnchor,constant: -padding),
                button.bottomAnchor.constraint(equalTo: view.bottomAnchor,constant: -13)
            ])
        } else {
            content.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor,constant: -20).isActive = true
        }
        // Measure with the clock controls expanded so opening them never needs
        // scrolling and does not change window size.
        refreshStorageWarning()
        let size = NSSize(width: width,height: ceil(view.fittingSize.height))
        view.setFrameSize(size)
        preferredContentSize = size
        refreshControls()
    }

    private func placeSideBySide(_ left: NSView,_ right: NSView,gap: CGFloat) -> NSView {
        let container = NSView()
        for column in [left,right] {
            column.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(column)
        }
        // Pack each column independently. Hiding the clock details must not
        // redistribute the empty space between controls in either column.
        let fitHeight = container.bottomAnchor.constraint(equalTo: right.bottomAnchor)
        fitHeight.priority = .init(1)
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            left.topAnchor.constraint(equalTo: container.topAnchor),
            right.topAnchor.constraint(equalTo: container.topAnchor),
            right.leadingAnchor.constraint(equalTo: left.trailingAnchor,constant: gap),
            right.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            container.bottomAnchor.constraint(greaterThanOrEqualTo: left.bottomAnchor),
            container.bottomAnchor.constraint(greaterThanOrEqualTo: right.bottomAnchor),
            fitHeight
        ])
        return container
    }
    private func verticalStack(spacing: CGFloat,views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.setHuggingPriority(.required,for: .vertical)
        return stack
    }
    private func section(_ title: String,views: [NSView]) -> NSStackView {
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 14,weight: .semibold)
        return verticalStack(spacing: 11,views: [heading]+views)
    }
    private func note(_ text: String,width: CGFloat) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.preferredMaxLayoutWidth = width
        label.textColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: 11)
        label.widthAnchor.constraint(equalToConstant: width).isActive = true
        return label
    }
    private func separator(_ width: CGFloat) -> NSView {
        let line = NSBox()
        line.boxType = .separator
        line.widthAnchor.constraint(equalToConstant: width).isActive = true
        line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return line
    }
    private func slider(_ index: Int,width: CGFloat,compact: Bool = false) -> NSView {
        let ranges = [AtlasSettings.speedControlRange,AtlasSettings.shapeDurationRange,0.15...3,0.35...2.5,0.4...1.2,0...1,
                      AtlasClockSettings.delayRange,AtlasClockSettings.delayRange,AtlasClockSettings.durationRange]
        let title = NSTextField(labelWithString: titles[index])
        let value = NSTextField(labelWithString: text(index,values[index]))
        value.textColor = .secondaryLabelColor
        value.font = .monospacedDigitSystemFont(ofSize: 12,weight: .regular)
        labels[index] = value
        let control = NSSlider(value: values[index],minValue: ranges[index].lowerBound,maxValue: ranges[index].upperBound,
                               target: self,action: #selector(change(_:)))
        control.tag = index
        control.isContinuous = true
        control.setAccessibilityLabel(titles[index])
        if compact {
            let labelWidth: CGFloat = 142
            let heading = controlRow(title,value,width: labelWidth)
            control.widthAnchor.constraint(equalToConstant: width-labelWidth-14).isActive = true
            let row = NSStackView(views: [heading,control])
            row.alignment = .centerY
            row.spacing = 14
            return row
        }
        control.widthAnchor.constraint(equalToConstant: width).isActive = true
        return verticalStack(spacing: 4,views: [controlRow(title,value,width: width),control])
    }
    private func controlRow(_ label: NSView,_ control: NSView,width: CGFloat) -> NSStackView {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1),for: .horizontal)
        spacer.widthAnchor.constraint(greaterThanOrEqualToConstant: 8).isActive = true
        let row = NSStackView(views: [label,spacer,control])
        row.alignment = .centerY
        row.spacing = 0
        row.widthAnchor.constraint(equalToConstant: width).isActive = true
        return row
    }
    private func powerChoice(_ title: String,width: CGFloat,action: Selector) -> (row: NSView,popup: NSPopUpButton) {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12)
        let popup = NSPopUpButton(frame: .zero,pullsDown: false)
        popup.addItems(withTitles: ["Vysoký výkon (60 FPS)","Nižší výkon (30 FPS)","Pouze hodiny"])
        popup.target = self
        popup.action = action
        popup.setAccessibilityLabel(title)
        popup.widthAnchor.constraint(equalToConstant: width).isActive = true
        return (verticalStack(spacing: 5,views: [label,popup]),popup)
    }
    private func toggle(_ title: String,width: CGFloat,action: Selector) -> (row: NSView,control: NSSwitch) {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 14,weight: .semibold)
        let control = NSSwitch()
        control.target = self
        control.action = action
        control.setAccessibilityLabel(title)
        return (controlRow(label,control,width: width),control)
    }
    func reload() {
        settings = .load()
        refreshControls()
    }
    private func refreshStorageWarning() {
        do { _ = try AtlasSettings.read(); storageWarning?.isHidden = true }
        catch { storageWarning?.stringValue = error.localizedDescription; storageWarning?.isHidden = false }
    }
    private func refreshControls() {
        refreshStorageWarning()
        batteryPopup?.selectItem(at: AtlasPowerMode.allCases.firstIndex(of: settings.batteryMode) ?? 2)
        adapterPopup?.selectItem(at: AtlasPowerMode.allCases.firstIndex(of: settings.adapterMode) ?? 1)
        christmasSwitch?.state = settings.holidaysEnabled ? .on : .off
        clockSwitch?.state = settings.clock.enabled ? .on : .off
        if let clockDetails,let rightColumn,clockDetails.isHidden == settings.clock.enabled {
            rightColumn.setVisibilityPriority(settings.clock.enabled ? .mustHold : .notVisible,for: clockDetails)
            clockDetails.isHidden = !settings.clock.enabled
        }
        for (index,value) in values.enumerated() { sliders[index]?.doubleValue = value; labels[index]?.stringValue = text(index,value) }
    }
    private func text(_ index: Int,_ value: Double) -> String {
        let detail: String
        switch index {
        case 0: detail = String(format: "%.1f×",value)
        case 1: detail = String(format: "≈ %.0f s",value)
        case 2: detail = String(format: "%.2f s",value)
        case 6,7,8:
            let seconds = Int(value.rounded()), minutes = seconds/60, rest = seconds%60
            detail = minutes == 0 ? "\(rest) s" : (rest == 0 ? "\(minutes) min" : "\(minutes) min \(rest) s")
        case 4: detail = String(format: "%.2f",value)
        default: detail = "\(Int(value*100)) %"
        }
        return detail
    }
    @objc private func change(_ slider: NSSlider) {
        let v = slider.doubleValue
        switch slider.tag {
        case 0: settings.speed = AtlasSettings.speed(forControl: v)
        case 1: settings.shapeDuration = v
        case 2: settings.trail = v
        case 3: settings.luminosity = v
        case 4: settings.lineWidth = v
        case 5: settings.glow = v
        case 6:
            settings.clock.earliest = (v/5).rounded()*5
            settings.clock.latest = max(settings.clock.latest,settings.clock.earliest)
        case 7:
            settings.clock.latest = (v/5).rounded()*5
            settings.clock.earliest = min(settings.clock.earliest,settings.clock.latest)
        case 8: settings.clock.duration = v.rounded()
        default: return
        }
        settings = settings.validated; settings.save(); apply(settings)
        refreshControls()
    }
    @objc private func toggleClock(_ sender: NSSwitch) {
        settings.clock.enabled = sender.state == .on
        settings.save(); apply(settings); refreshControls()
    }
    @objc private func toggleChristmas(_ sender: NSSwitch) {
        settings.holidaysEnabled = sender.state == .on
        settings.save(); apply(settings); refreshControls()
    }
    @objc private func changeBatteryMode(_ sender: NSPopUpButton) {
        guard AtlasPowerMode.allCases.indices.contains(sender.indexOfSelectedItem) else { return }
        settings.batteryMode = AtlasPowerMode.allCases[sender.indexOfSelectedItem]
        settings.save(); apply(settings)
    }
    @objc private func changeAdapterMode(_ sender: NSPopUpButton) {
        guard AtlasPowerMode.allCases.indices.contains(sender.indexOfSelectedItem) else { return }
        settings.adapterMode = AtlasPowerMode.allCases[sender.indexOfSelectedItem]
        settings.save(); apply(settings)
    }
    @objc private func finish() { done?() }
}
