import AppKit
import ScreenSaver
import ObjectiveC

func check(_ condition: @autoclosure ()->Bool,_ message: String) {
    guard condition() else {
        FileHandle.standardError.write(Data((message+"\n").utf8))
        exit(1)
    }
}
for (control, speed) in [(1.0, 6.0), (5.0, 12.0), (10.0, 24.0)] {
    check(abs(AtlasSettings.speed(forControl: control)-speed)<0.000001,"Nesprávný převod stupnice rychlosti.")
    check(abs(AtlasSettings(speed: speed).speedControlValue-control)<0.000001,"Uložené tempo má nesprávnou polohu ovladače.")
}
var previousSpeed = 0.0
for tick in 0...900 {
    let control = 1+Double(tick)/100
    let speed = AtlasSettings.speed(forControl: control)
    check(speed>previousSpeed,"Stupnice rychlosti není rostoucí.")
    check(abs(AtlasSettings(speed: speed).speedControlValue-control)<0.000001,"Převod rychlosti mění uložené tempo.")
    previousSpeed = speed
}
check(AtlasSettings(speed: 0.3).validated.speed == 6,"Staré pomalé nastavení nepřešlo na nové minimum.")
check(AtlasSettings(speed: 12).validated.speed == 12,"Staré tempo se při načtení změnilo.")
check(AtlasSettings(speed: .nan).validated.speed == 6,"Neplatné tempo nemá výchozí hodnotu.")
print("Nová stupnice 1–10×, zachování tempa a převody 6/12/24 prošly.")

_ = NSApplication.shared
for fps in [30,60,120,144] {
    var playback = AtlasPlaybackEnvelope()
    playback.setPaused(true,duration: 2,at: 0)
    var elapsed = 0.0
    for frame in 0..<fps*4 {
        elapsed += playback.animationTime(from: Double(frame)/Double(fps),to: Double(frame+1)/Double(fps))
        playback.setPaused(true,duration: 2,at: Double(frame+1)/Double(fps))
    }
    check(abs(elapsed-1)<0.000001 && playback.rate(at: 4) == 0,"Brzdění závisí na frekvenci snímků nebo se stále obnovuje.")
    playback.setPaused(false,duration: 2,at: 4)
    check(playback.rate(at: 4) == 0,"Obnovení přehrávání má skok.")
    check(abs(playback.animationTime(from: 4,to: 6)-1)<0.000001,"Rozjezd neposouvá čas plynule.")
    playback.setPaused(true,duration: 2,at: 7)
    let rate = playback.rate(at: 7.4)
    playback.setPaused(false,duration: 2,at: 7.4)
    check(abs(playback.rate(at: 7.4)-rate)<0.000001,"Změna směru brzdění má skok.")
    playback.setPaused(true,duration: 0,at: 7.5)
    check(playback.rate(at: 7.5) == 0 && playback.animationTime(from: 7.5,to: 20) == 0,"Urgentní pauza stále posouvá animaci.")
}
for flag in 0..<7 {
    var state = AtlasPauseState()
    switch flag {
    case 0: state.asleep = true
    case 1: state.inactive = true
    case 2: state.locked = true
    case 3: state.saver = true
    case 4: state.fullscreen = true
    case 5: state.hidden = true
    default: state.manual = true
    }
    check(state.paused,"Důvod pauzy nezastavil přehrávání.")
    check(state.urgent == (flag<4),"Nesprávná priorita okamžité pauzy.")
}
var combined = AtlasPauseState(); combined.fullscreen = true; combined.manual = true
combined.manual = false
check(combined.systemPaused && combined.paused,"Ruční pokračování obešlo pauzu při celé obrazovce.")
combined.manual = true; combined.fullscreen = false
check(combined.paused && !combined.systemPaused,"Návrat z celé obrazovky zrušil ruční pauzu.")
print("Pauzy, priority a dvousekundové brzdění při 30–144 Hz prošly.")

guard let service = NSClassFromString("NSServiceViewController") else { fatalError("Služba ViewBridge není dostupná.") }
check(AtlasExtensionViewController.isSubclass(of: service),"Nesprávná nadtřída spořiče.")
check(AtlasConfigurationViewController.isSubclass(of: service),"Nesprávná nadtřída konfigurace.")
check(class_getInstanceMethod(AtlasConfigurationViewController.self,NSSelectorFromString("configureSheetDidEnd")) != nil,"Chybí ukončení voleb rozšíření.")
for name in ["AtlasExtension","AtlasExtensionViewController","AtlasConfigurationViewController"] { check(NSClassFromString(name) != nil,"Chybí třída rozšíření.") }
print("Rozšíření splňuje runtime rozhraní ViewBridge.")

let options = AtlasOptionsController(apply: { _ in },done: {})
_ = options.view; options.view.layoutSubtreeIfNeeded()
let stack = options.view
check(options.preferredContentSize.width>=520 && !stack.subviews.contains { $0 is NSScrollView },
      "Nastavení je úzké nebo stále obsahuje rolování.")
func optionControls<T: NSView>(_ type: T.Type,in view: NSView) -> [T] {
    let children = (view as? NSStackView)?.arrangedSubviews ?? view.subviews
    return (view as? T).map { [$0] } ?? children.flatMap { optionControls(type,in: $0) }
}
let visibleSliderTags = optionControls(NSSlider.self,in: stack).filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.tag).sorted()
let expectedSliderTags = Array(0..<(AtlasSettings.load().clock.enabled ? 9 : 6))
check(visibleSliderTags == expectedSliderTags,"Ovladače obrazu nebo časování nemají správnou viditelnost.")

// Exercise actual Metal/ScreenSaverView lifecycle without writing user cursors.
_ = try AtlasRenderer()
let saver = AtlasSaverView(frame: NSRect(x: 0,y: 0,width: 640,height: 400),isPreview: true)!
let window = NSWindow(contentRect: saver.frame,styleMask: [.titled],backing: .buffered,defer: false)
window.isReleasedWhenClosed = false; window.contentView = saver; window.orderFrontRegardless()
RunLoop.current.run(until: Date().addingTimeInterval(0.1))
saver.startAnimation()
for _ in 0..<20 { saver.animateOneFrame() }
let count = saver.animationFrameCount
check(count>0,"Systémový spořič nevykreslil první snímek.")
saver.startAnimation(); check(saver.animationFrameCount == count,"Opakovaný start resetoval obraz.")
saver.stopAnimation(); saver.requestIdlePreview(true)
for _ in 0..<10 { saver.animateOneFrame() }
check(saver.animationFrameCount == count,"Zastavený spořič pokračuje ve vykreslování.")
let sheetA = saver.configureSheet!, sheetB = saver.configureSheet!
check(sheetA !== sheetB && saver.hasConfigureSheet,"Volby spořiče nelze otevřít opakovaně.")
saver.startAnimation(); saver.animateOneFrame()
check(saver.animationFrameCount>count,"Spořič po zastavení nepokračuje.")
saver.stopAnimation(); window.orderOut(nil)
print("Metal lifecycle, opakovaný start/stop, klid a opakované volby prošly.")

// Adapter changes can reverse a morph at any point without a blend jump.
var battery = AtlasPersistentClock()
let date = ISO8601DateFormatter().date(from: "2026-12-08T22:59:59Z")!
check(battery.frame(at: 0,date: date) == nil,"Na adaptéru vznikly úsporné hodiny.")
battery.setEnabled(true,at: 0)
check(battery.frame(at: 0,date: date)!.blend == 0,"Vstup do hodin má skok.")
let halfway = battery.frame(at: 1.7,date: date)!
check(abs(halfway.blend-0.5)<0.00001,"Morph do hodin není plynulý.")
battery.setEnabled(false,at: 1.7)
check(battery.frame(at: 1.7,date: date)!.blend == halfway.blend,"Přepojení uprostřed morphu má skok.")
check(battery.frame(at: 5.2,date: date) == nil,"Návrat na adaptér neobnovil kresbu.")
battery.setEnabled(true,at: 10)
let formed = battery.frame(at: 14,date: date)!
check(formed.blend == 1 && formed.glyphBlend == 1 && !battery.needsAnimation(at: 14),"Hotové hodiny stále animují.")
let nextDate = date.addingTimeInterval(1)
let change = battery.frame(at: 15,date: nextDate)!
check(change.glyphBlend == 0 && battery.needsAnimation(at: 15),"Změna minuty nemá animaci.")
check(change.digits.x == formed.digits.z && change.digits.z == AtlasClock.encode(nextDate).x,"Morph číslic ztratil starý nebo nový čas.")
let halfDigit = battery.frame(at: 15+AtlasPersistentClock.digitDuration/2,date: nextDate)!
check(abs(halfDigit.glyphBlend-0.5)<0.00001,"Číslice nemají plynulý přechod.")
let digitEnd = 15+AtlasPersistentClock.digitDuration+0.1
let complete = battery.frame(at: digitEnd,date: nextDate)!
check(complete.glyphBlend == 1 && !battery.needsAnimation(at: digitEnd),"GPU po přechodu číslic neusne.")
let correctedDate = nextDate.addingTimeInterval(-3600)
check(battery.frame(at: 17,date: correctedDate)!.digits.z == AtlasClock.encode(correctedDate).x,"Oprava systémových hodin se nepromítla.")
check(AtlasPersistentClock.nextMinute(after: date).timeIntervalSince(date) == 1,"Časovač není zarovnaný na minutu.")
print("Baterie: obousměrný morph, rychlé přepojení, půlnoc a krátký morph číslic prošly.")

let powerOutput = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/power-checks")
try FileManager.default.createDirectory(at: powerOutput,withIntermediateDirectories: true)
let powerRenderer = try AtlasRenderer(settings: AtlasSettings(),seed: 12345,elapsed: 180,shapeElapsed: 67)
let powerTarget = try powerRenderer.makeSnapshotTarget(width: 960,height: 600)
var powerScene = AtlasPersistentClock(); powerScene.setEnabled(true,at: 0)
var stillPixels: Data?
for (name,time,instant) in [("start",0.0,date),("morph",1.7,date),("clock",4.0,date),("digit-morph",5+AtlasPersistentClock.digitDuration/2,nextDate),("next-minute",5+AtlasPersistentClock.digitDuration+0.1,nextDate)] {
    // Observe the minute first, then sample the middle of its morph.
    if name == "digit-morph" { _ = powerScene.frame(at: 5,date: nextDate) }
    let frame = powerScene.frame(at: time,date: instant)!
    try powerRenderer.render(target: powerTarget,delta: 1.0/30,wait: true,powerClock: frame)
    let image = AtlasRenderer.snapshot(powerTarget)
    try image.representation(using: .png,properties: [:])!.write(to: powerOutput.appendingPathComponent(name+".png"))
    if name == "next-minute" {
        stillPixels = Data(bytes: image.bitmapData!,count: image.bytesPerRow*image.pixelsHigh)
        try powerRenderer.render(target: powerTarget,delta: 1.0/30,wait: true,powerClock: frame)
        let repeatImage = AtlasRenderer.snapshot(powerTarget)
        check(stillPixels == Data(bytes: repeatImage.bitmapData!,count: repeatImage.bytesPerRow*repeatImage.pixelsHigh),"Statické hodiny kumulují stopu nebo mění jas.")
    }
}
check(powerRenderer.elapsed == 180 && powerRenderer.shapeElapsed == 67,"Úsporné hodiny posunuly uložený vývoj kresby.")
powerScene.setEnabled(false,at: 7)
try powerRenderer.render(target: powerTarget,delta: 1.0/30,wait: true,powerClock: powerScene.frame(at: 8.7,date: nextDate))
try AtlasRenderer.snapshot(powerTarget).representation(using: .png,properties: [:])!.write(to: powerOutput.appendingPathComponent("return.png"))
check(powerRenderer.elapsed == 180 && powerRenderer.shapeElapsed == 67,"Návratový morph posouvá podklad.")
try powerRenderer.render(target: powerTarget,delta: 1.0/30,wait: true)
check(powerRenderer.elapsed>180 && powerRenderer.shapeElapsed>67,"Kresba po návratu nepokračuje.")
print("Metal: úsporné hodiny, čistá výměna číslic, stabilní jas a zachování obou časů kresby prošly.")

// Exercise the real MTKView loop. No power adapter manipulation or user state.
let powerView = AtlasView(frame: NSRect(x: 0,y: 0,width: 640,height: 400),renderer: powerRenderer)
powerView.setBatteryPower(false)
let powerWindow = NSWindow(contentRect: powerView.frame,styleMask: [.titled],backing: .buffered,defer: false)
powerWindow.isReleasedWhenClosed = false; powerWindow.contentView = powerView; powerWindow.orderFrontRegardless()
powerView.setBatteryPower(true)
let frozenTime = powerRenderer.elapsed
RunLoop.current.run(until: Date().addingTimeInterval(4))
if !powerView.isPaused { RunLoop.current.run(until: Date().addingTimeInterval(AtlasPersistentClock.digitDuration+0.2)) }
check(powerView.isPaused,"MTKView po vytvoření hodin dál běží.")
let heldFrames = powerRenderer.frameCount
RunLoop.current.run(until: Date().addingTimeInterval(0.25))
// A real minute boundary is allowed to start the short digit burst.
if powerView.isPaused { check(powerRenderer.frameCount == heldFrames,"Statické hodiny posílají další snímky na GPU.") }
check(powerRenderer.elapsed == frozenTime,"Během hodin se změnil vývoj kresby.")
if ProcessInfo.processInfo.environment["ATLAS_CHECK_REAL_MINUTE"] == "1" {
    let beforeMinute = powerRenderer.frameCount
    RunLoop.current.run(until: AtlasPersistentClock.nextMinute(after: Date()).addingTimeInterval(AtlasPersistentClock.digitDuration+0.5))
    check(powerRenderer.frameCount>beforeMinute && powerView.isPaused,"Minutový časovač neprobudil a znovu neuspával GPU.")
    check(powerRenderer.elapsed == frozenTime,"Minutový morph posunul kresbu.")
    print("Skutečná změna minuty probudila GPU jen pro morph číslic a opět ho uspala.")
}
powerView.setPlaybackSuspended(true,immediate: true)
let hiddenFrames = powerRenderer.frameCount
powerView.setBatteryPower(false)
RunLoop.current.run(until: Date().addingTimeInterval(0.2))
check(powerRenderer.frameCount == hiddenFrames && powerView.isPaused,"Adaptér obešel systémovou pauzu.")
powerView.setPlaybackSuspended(false,immediate: true)
RunLoop.current.run(until: Date().addingTimeInterval(3.8))
check(!powerView.isPaused && powerRenderer.elapsed>frozenTime,"Po připojení se neobnovila animace.")
powerView.setPlaybackSuspended(true,immediate: true); powerWindow.orderOut(nil)
print("MTKView: skutečný render loop po morphu usne, systémová pauza má přednost a adaptér obnoví kresbu.")

// ScreenSaverView must also reduce its HOST callback cadence, not just skip GPU.
func startAwayFromMinuteBoundary(for duration: TimeInterval) {
    let boundary = AtlasPersistentClock.nextMinute(after: Date())
    if boundary.timeIntervalSinceNow < duration {
        RunLoop.current.run(until: boundary.addingTimeInterval(0.1))
    }
}
startAwayFromMinuteBoundary(for: 6)
window.orderFrontRegardless()
saver.startAnimation()
saver.canvas!.applySettings(AtlasSettings())
saver.canvas!.setBatteryPower(true)
let saverDeadline = Date().addingTimeInterval(4.3)
while Date()<saverDeadline {
    saver.animateOneFrame()
    RunLoop.current.run(until: Date().addingTimeInterval(1.0/30))
}
check(saver.animationTimeInterval>1,"Systémový spořič na baterii stále žádá 30 callbacků za sekundu.")
let saverHeldFrames = saver.animationFrameCount
for _ in 0..<4 { saver.animateOneFrame() }
check(saver.animationFrameCount == saverHeldFrames,"Bateriový spořič při stejném čase znovu vykresluje.")
saver.canvas!.setBatteryPower(false)
check(abs(saver.animationTimeInterval-1.0/30)<0.00001,"Adaptér neobnovil snímkování systémového spořiče.")
saver.stopAnimation()
print("Systémový spořič na baterii zpomalí i host callbacky a po připojení je obnoví.")

// v1.0.0 settings gain the new default without changing saved appearance.
let releaseSettings = try JSONDecoder().decode(AtlasSettings.self,from: Data(#"{"speed":12,"trail":0.8,"glow":0.4}"#.utf8))
check(releaseSettings.batteryMode == .clock && releaseSettings.adapterMode == .reduced && releaseSettings.speed == 12 && releaseSettings.glow == 0.4,"Nová volba změnila nastavení vydání 1.0.0.")
var disabledBattery = releaseSettings; disabledBattery.batteryMode = .reduced
let storedBattery = try JSONDecoder().decode(AtlasSettings.self,from: JSONEncoder().encode(disabledBattery))
check(storedBattery.batteryMode == .reduced && storedBattery.adapterMode == .reduced,"Volba bateriových hodin se neukládá.")
let optionSwitches = optionControls(NSSwitch.self,in: stack)
let powerPopups = optionControls(NSPopUpButton.self,in: stack)
check(optionSwitches.count == 2 && powerPopups.count == 2 && powerPopups.allSatisfy { $0.numberOfItems == 3 },"Chybí volby režimu pro baterii a napájení ze zdroje.")

// A teleport does not trigger early, wakes on its own deadline, then sleeps.
var travel = AtlasPersistentClock(); travel.setEnabled(true,at: 0)
_ = travel.frame(at: 4,date: date)
let beforeTravel = travel.frame(at: 303.39,date: date)!
check(beforeTravel.teleport<0 && !travel.needsAnimation(at: 303.39),"Teleport začal před pěti minutami.")
let travelStart = travel.frame(at: 303.4,date: date)!
check(travelStart.teleport == 0 && travel.needsAnimation(at: 303.4),"Pětiminutový teleport se nespustil.")
check(abs(travelStart.destination.x-travelStart.position.x)+abs(travelStart.destination.y-travelStart.position.y)>=0.8,"Nová pozice je příliš blízko původní.")
var teleportImages = [Data]()
for (name,offset) in [("teleport-wave",0.55),("teleport-veil",1.55),("teleport-arrival",2.55),("teleport-settled",3.3)] {
    let instant = travel.frame(at: 303.4+offset,date: date)!
    try powerRenderer.render(target: powerTarget,delta: 1.0/30,wait: true,powerClock: instant)
    let image = AtlasRenderer.snapshot(powerTarget)
    let png = image.representation(using: .png,properties: [:])!
    teleportImages.append(png)
    try png.write(to: powerOutput.appendingPathComponent(name+".png"))
}
let arrived = travel.frame(at: 307,date: date)!
check(arrived.position == travelStart.destination && arrived.teleport<0 && !travel.needsAnimation(at: 307),"Teleport nedokončil přesun nebo stále vykresluje.")
check(teleportImages[0] != teleportImages[1] && teleportImages[1] != teleportImages[3],"Teleport nemá viditelný průběh.")
travel.changePosition(at: 310)
check(travel.frame(at: 310,date: date)!.teleport == 0,"Ruční teleport nezačal ihned.")
_ = travel.frame(at: 314,date: date)
let justBeforeWake = Date(timeIntervalSince1970: 120.5)
let wake = travel.nextRefresh(after: justBeforeWake,at: 609.9)
check(abs(wake.timeIntervalSince(justBeforeWake)-0.1)<0.00001,"Časovač čeká na další minutu místo termínu teleportu.")

// Manual mode is independent of the adapter and the saved automatic switch.
powerView.applySettings(disabledBattery)
powerView.setBatteryPower(true)
check(!powerView.clockOnlyEnabled,"Vypnutá volba byla na baterii ignorována.")
powerView.forceClock = true
check(powerView.clockOnlyEnabled,"Ruční hodiny vyžadují baterii nebo povolenou automatiku.")
powerView.forceClock = false
check(!powerView.clockOnlyEnabled,"Zrušené zatržítko ponechalo ruční hodiny.")
powerView.setPlaybackSuspended(true,immediate: true)
print("Nastavení 1.0.0, vypnutí automatiky, ruční režim i teleport po pěti minutách prošly.")

// All placement edges retain the whole clock on landscape/portrait/ultrawide.
let edgeDigits = AtlasClock.encode(date)
for (width,height) in [(960,600),(600,960),(1600,450)] {
    let target = try powerRenderer.makeSnapshotTarget(width: width,height: height)
    for (index,position) in [SIMD2<Float>(-1,-1),SIMD2(1,-1),SIMD2(-1,1),SIMD2(1,1)].enumerated() {
        let frame = AtlasPowerFrame(blend: 1,digits: SIMD4(edgeDigits.x,edgeDigits.y,edgeDigits.x,edgeDigits.y),glyphBlend: 1,position: position)
        try powerRenderer.render(target: target,delta: 0,wait: true,powerClock: frame)
        let image = AtlasRenderer.snapshot(target)
        var minX = width, minY = height, maxX = 0, maxY = 0
        for y in 0..<height { for x in 0..<width {
            let p = image.bitmapData!+y*image.bytesPerRow+x*4
            if max(p[0],max(p[1],p[2]))>32 {
                minX = min(minX,x); maxX = max(maxX,x)
                minY = min(minY,y); maxY = max(maxY,y)
            }
        } }
        check(minX>=Int(Double(width)*0.09) && maxX<Int(Double(width)*0.91)
              && minY>=Int(Double(height)*0.09) && maxY<Int(Double(height)*0.91),"Hodiny nebo záře přesahují bezpečný okraj.")
        let horizontalInset = position.x<0 ? minX : width-1-maxX
        let verticalInset = position.y<0 ? minY : height-1-maxY
        check(horizontalInset<Int(Double(width)*0.17) && verticalInset<Int(Double(height)*0.17),"Hodiny se nedostaly k okrajům obrazovky.")
        if index == 3 {
            try image.representation(using: .png,properties: [:])!.write(to: powerOutput.appendingPathComponent("edge-\(width)x\(height).png"))
        }
    }
}
print("Skutečné GPU obrysy hodin dosahují k okrajům s rezervou na široké, svislé i ultraširoké ploše.")

// Invalid cursors must be safe in the shared core and rejected by the native
// renderer before touching Metal. No real user preferences are altered.
for time in [Double.infinity, -Double.infinity, Double.nan, -1, 1e30] {
    var safe = AtlasJourney(seed: 1,elapsed: time,shapeElapsed: time)
    let u = safe.frame(delta: 0,width: 640,height: 400,backing: 1,appearance: AtlasSettings(),localTime: AtlasLocalTime(date: date))
    check(safe.elapsed == 0 && u.layout.x.isFinite,"Neplatný čas pronikl do sdíleného generátoru.")
    do { _ = try AtlasRenderer(settings: AtlasSettings(),elapsed: time); check(false,"Renderer přijal neplatný čas.") }
    catch { }
}
let suite = "cz.coolajz.Atlas.Integration."+UUID().uuidString
let isolated = UserDefaults(suiteName: suite)!
isolated.removePersistentDomain(forName: suite)
let broken = Data("neplatny JSON".utf8)
isolated.set(broken,forKey: "geometricAppearance")
check(!AtlasSettings().save(to: isolated),"Nečitelné nastavení bylo přepsáno.")
check(isolated.data(forKey: "geometricAppearance") == broken,"Původní nečitelná data se změnila.")
isolated.removeObject(forKey: "geometricAppearance")
isolated.set(Data(#"{"speed":12,"trail":0.8,"glow":0.4}"#.utf8),forKey: "geometricAppearance")
let supported = try AtlasSettings.read(from: isolated)
check(supported.speed == 12 && supported.trail == 0.8 && supported.glow == 0.4,"Nastavení 1.0.0 změnilo vzhled.")
check(!supported.save(to: isolated),"Beze změny se znovu uložilo nastavení.")
isolated.set("123",forKey: AtlasField.journeySeedKey)
isolated.set(50.0,forKey: AtlasField.journeyTimeKey)
let cursor = try AtlasJourneyCursor.load(from: isolated)
check(cursor == AtlasJourneyCursor(seed: 123,elapsed: 50,shapeElapsed: 50),"Chybějící tvarový čas nedostal původní hodnotu.")
check(!cursor.save(to: isolated),"Beze změny se znovu uložil kurzor.")
isolated.set(Double.infinity,forKey: AtlasField.journeyTimeKey)
do { _ = try AtlasJourneyCursor.load(from: isolated); check(false,"Neplatný uložený čas nebyl ohlášen.") }
catch { }
check(!cursor.save(to: isolated) && isolated.double(forKey: AtlasField.journeyTimeKey).isInfinite,"Neplatná uložená pozice byla přepsána.")
isolated.removePersistentDomain(forName: suite)
print("Neplatné časy, ochrana poškozených dat, přechod z 1.0.0 a vynechání nezměněných zápisů prošly.")

let resizeRenderer = try AtlasRenderer(settings: AtlasSettings(),seed: 12345)
let resizeView = AtlasView(frame: NSRect(x: 0,y: 0,width: 800,height: 500),renderer: resizeRenderer)
let resizeWindow = NSWindow(contentRect: resizeView.frame,styleMask: [.titled,.resizable],backing: .buffered,defer: false)
resizeWindow.isReleasedWhenClosed = false; resizeWindow.contentView = resizeView
resizeWindow.orderFrontRegardless(); resizeView.forceClock = true
RunLoop.current.run(until: Date().addingTimeInterval(AtlasPersistentClock.morphDuration+AtlasPersistentClock.digitDuration+0.3))
if !resizeView.isPaused { RunLoop.current.run(until: Date().addingTimeInterval(AtlasPersistentClock.digitDuration+0.2)) }
check(resizeView.isPaused,"Hodiny před resize testem nejsou v klidu.")
let beforeResize = resizeRenderer.frameCount
resizeWindow.setContentSize(NSSize(width: 1100,height: 550))
RunLoop.current.run(until: Date().addingTimeInterval(0.3))
check(resizeRenderer.frameCount>beforeResize,"Pozastavené hodiny po resize nemají nový snímek.")
resizeView.setPlaybackSuspended(true,immediate: true)
let sleepingResize = resizeRenderer.frameCount
resizeWindow.setContentSize(NSSize(width: 900,height: 600))
RunLoop.current.run(until: Date().addingTimeInterval(0.2))
check(resizeRenderer.frameCount == sleepingResize,"Resize obešel systémovou pauzu.")
resizeView.setPlaybackSuspended(false,immediate: true)
RunLoop.current.run(until: Date().addingTimeInterval(0.2))
check(resizeRenderer.frameCount>sleepingResize,"Po probuzení se nepřekreslila nová plocha.")
var errors = 0
resizeView.failureHandler = { _ in errors += 1 }
resizeRenderer.recordGPUFailure(AtlasError.unavailable("Testovaná chyba dokončení GPU"))
resizeRenderer.recordGPUFailure(AtlasError.unavailable("Opakovaná chyba"))
let failedFrames = resizeRenderer.frameCount
resizeView.draw(); resizeView.forceClock = false
RunLoop.current.run(until: Date().addingTimeInterval(0.3))
check(errors == 1 && resizeView.isPaused && resizeRenderer.frameCount == failedFrames,"Chyba GPU nezastavila vykreslování nebo se hlásí opakovaně.")
resizeWindow.orderOut(nil)
print("Resize a probuzení hodin respektují pauzu; simulovaná chyba dokončení GPU zastaví smyčku a hlásí se jednou.")

// Monitor/rate changes use measured elapsed time, not frame counts. Exercise
// both the shared generator and envelope over mixed refresh-rate intervals.
var cadenceJourney = AtlasJourney(seed: 12345)
var wallTime = 0.0
for fps in [30,60,120,144,24,75,30] {
    for _ in 0..<fps {
        _ = cadenceJourney.frame(delta: 1/Double(fps),width: 1600,height: 1000,backing: fps%2 == 0 ? 2 : 1,
                                 appearance: AtlasSettings(),localTime: AtlasLocalTime(date: date))
        wallTime += 1/Double(fps)
    }
}
check(abs(cadenceJourney.elapsed-wallTime*AtlasSettings.defaultSpeed)<1e-8,"Přepnutí frekvence změnilo rychlost kresby.")
check(abs(cadenceJourney.shapeElapsed-wallTime*24/AtlasSettings.defaultShapeDuration)<1e-8,"Přepnutí frekvence změnilo morphování.")
let monitorRenderer = try AtlasRenderer(settings: AtlasSettings(),seed: 12345,elapsed: 180)
let monitorView = AtlasView(frame: NSRect(x: 0,y: 0,width: 640,height: 400),renderer: monitorRenderer)
let monitorWindow = NSWindow(contentRect: monitorView.frame,styleMask: [.titled,.resizable],backing: .buffered,defer: false)
monitorWindow.isReleasedWhenClosed = false; monitorWindow.contentView = monitorView; monitorWindow.orderFrontRegardless()
monitorView.forceClock = true
RunLoop.current.run(until: Date().addingTimeInterval(AtlasPersistentClock.morphDuration+AtlasPersistentClock.digitDuration+0.2))
let savedTime = monitorRenderer.elapsed
for (width,height,scale) in [(1600,1000,1.0),(3024,1964,2.0),(1920,1080,1.0),(3840,2160,2.0)] {
    let before = monitorRenderer.frameCount
    // Simulate the resulting drawable/DPI notifications; no physical cable
    // operation or system resolution change is performed by this test.
    monitorView.drawableSize = CGSize(width: width,height: height)
    monitorView.viewDidChangeBackingProperties()
    monitorView.displayConfigurationDidChange()
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    check(monitorRenderer.frameCount>before,"Změna monitoru/DPI nepřekreslila pozastavené hodiny.")
    check(monitorRenderer.elapsed == savedTime,"Přepojení monitoru posunulo pozastavenou kresbu.")
    check(monitorView.preferredFramesPerSecond == 30,"Přepojení převzalo vysokou frekvenci monitoru bez omezení.")
    let snapshot = try monitorRenderer.makeSnapshotTarget(width: width,height: height)
    try monitorRenderer.render(target: snapshot,delta: 0,backing: scale,wait: true,
                               powerClock: AtlasPowerFrame(blend: 1,digits: SIMD4(edgeDigits.x,edgeDigits.y,edgeDigits.x,edgeDigits.y),glyphBlend: 1))
}
monitorView.setPlaybackSuspended(true,immediate: true); monitorWindow.orderOut(nil)
print("Přechody rozlišení/DPI a kadencí 24–144 Hz zachovají čas, 30 FPS preferenci a překreslí hodiny.")

// A command from the preceding journey must not overwrite a newly restarted
// cursor; only a successfully completed frame can advance persisted time.
let confirmed = try AtlasRenderer(settings: AtlasSettings(),seed: 111,elapsed: 40)
let confirmedTarget = try confirmed.makeSnapshotTarget(width: 640,height: 400)
try confirmed.render(target: confirmedTarget,delta: 1.0/30,wait: false)
confirmed.restart()
let restarted = confirmed.completedCursor
RunLoop.current.run(until: Date().addingTimeInterval(0.1))
check(confirmed.completedCursor == restarted,"Dokončený starý snímek přepsal novou kresbu.")
try confirmed.render(target: confirmedTarget,delta: 1.0/30,wait: true)
check(confirmed.completedCursor.elapsed == confirmed.elapsed && confirmed.completedCursor.seed == confirmed.seed,"Potvrzený snímek neposunul ukládanou pozici.")
let lastGood = confirmed.completedCursor
confirmed.recordGPUFailure(AtlasError.unavailable("Testovaná chyba"))
do { try confirmed.render(target: confirmedTarget,delta: 1.0/30,wait: true); check(false,"Po chybě GPU pokračuje odesílání.") }
catch { }
check(confirmed.completedCursor == lastGood,"Chyba GPU změnila poslední potvrzenou pozici.")
print("Potvrzený kurzor chrání restart kresby i poslední platný stav při chybě GPU.")

// The current source selects its own profile, with a live 30 FPS clock on AC.
let modesRenderer = try AtlasRenderer(settings: AtlasSettings(),seed: 873)
let modesView = AtlasView(frame: NSRect(x: 0,y: 0,width: 640,height: 400),renderer: modesRenderer)
let modesWindow = NSWindow(contentRect: modesView.frame,styleMask: [.titled],backing: .buffered,defer: false)
modesWindow.isReleasedWhenClosed = false
modesWindow.contentView = modesView; modesWindow.orderFrontRegardless()
var modes = AtlasSettings()
modes.batteryMode = .high; modes.adapterMode = .reduced
modesView.applySettings(modes)
modesView.setBatteryPower(false)
check(modesView.preferredFramesPerSecond == 30 && !modesView.clockOnlyEnabled,"Nesprávný režim ze zdroje.")
modesView.setBatteryPower(true)
check(modesView.preferredFramesPerSecond == 60 && modesView.nextFrameInterval == 1.0/60 && !modesView.clockOnlyEnabled,
      "Bateriový režim 60 FPS se neaktivoval.")
modes.batteryMode = .reduced; modes.adapterMode = .high
modesView.applySettings(modes)
check(modesView.preferredFramesPerSecond == 30,"Na baterii se nepoužilo 30 FPS.")
modesView.setBatteryPower(false)
check(modesView.preferredFramesPerSecond == 60,"Ze zdroje se nepoužilo 60 FPS.")
modes.adapterMode = .clock; modes.batteryMode = .clock
modesView.applySettings(modes)
let clockCursor = modesRenderer.elapsed
RunLoop.current.run(until: Date().addingTimeInterval(AtlasPersistentClock.morphDuration+0.2))
let liveTarget = try modesRenderer.makeSnapshotTarget(width: 640,height: 400)
try modesView.renderSnapshot(target: liveTarget)
let firstFrame = AtlasRenderer.snapshot(liveTarget).representation(using: .png,properties: [:])!
RunLoop.current.run(until: Date().addingTimeInterval(0.18))
try modesView.renderSnapshot(target: liveTarget)
let secondFrame = AtlasRenderer.snapshot(liveTarget).representation(using: .png,properties: [:])!
check(firstFrame != secondFrame && !modesView.isPaused && modesView.preferredFramesPerSecond == 30 && modesRenderer.elapsed == clockCursor,
      "Vlákna hodin na adaptéru se nepohybují nebo posouvají původní kresbu.")
// The minute animation may legitimately wake the renderer during this check.
startAwayFromMinuteBoundary(for: AtlasPersistentClock.digitDuration+0.5)
modesView.setBatteryPower(true)
RunLoop.current.run(until: Date().addingTimeInterval(AtlasPersistentClock.digitDuration+0.15))
let stopped = modesRenderer.frameCount
RunLoop.current.run(until: Date().addingTimeInterval(0.15))
check(modesView.isPaused && modesRenderer.frameCount == stopped,"Hodiny po odpojení adaptéru nepřešly do klidu.")
modesView.setPlaybackSuspended(true,immediate: true); modesWindow.orderOut(nil)

saver.startAnimation()
saver.canvas!.setBatteryPower(false)
var saverPerformance = AtlasSettings(); saverPerformance.adapterMode = .high
saver.canvas!.applySettings(saverPerformance)
check(abs(saver.animationTimeInterval-1.0/60)<0.00001,"Časovač systémového spořiče nepřevzal 60 FPS.")
saver.stopAnimation()
print("Profily napájení, animované hodiny ze zdroje, klid na baterii a 60 FPS časovač spořiče prošly.")
