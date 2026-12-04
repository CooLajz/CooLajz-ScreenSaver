// C ABI used by the browser host. Calendar and persistence stay with the host.
private var journey = AtlasJourney(seed: 0)
private var appearance = AtlasSettings()
private let output: UnsafeMutablePointer<AtlasUniforms> = {
    let output = UnsafeMutablePointer<AtlasUniforms>.allocate(capacity: 1)
    output.initialize(to: AtlasField(seed: 0).uniforms(time: 0, delta: 0, width: 1, height: 1, settings: AtlasSettings()))
    return output
}()

@_cdecl("atlas_reset")
func atlasReset(_ seed: UInt64, _ elapsed: Double, _ shapeElapsed: Double) {
    journey = AtlasJourney(seed: seed, elapsed: elapsed, shapeElapsed: shapeElapsed)
}

@_cdecl("atlas_configure")
func atlasConfigure(_ speed: Double, _ duration: Double, _ trail: Double,
                    _ luminosity: Double, _ lineWidth: Double, _ glow: Double,
                    _ clock: Int32, _ holidays: Int32, _ earliest: Double, _ latest: Double, _ clockDuration: Double) {
    appearance.speed = AtlasSettings.speed(forControl: speed)
    appearance.shapeDuration = duration
    appearance.trail = trail
    appearance.luminosity = luminosity
    appearance.lineWidth = lineWidth
    appearance.glow = glow
    appearance.clock = AtlasClockSettings(earliest: earliest, latest: latest, duration: clockDuration, enabled: clock != 0)
    appearance.holidaysEnabled = holidays != 0
    appearance = appearance.validated
}

@_cdecl("atlas_show_clock")
func atlasShowClock() { journey.showClockNow(settings: appearance) }

@_cdecl("atlas_show_christmas")
func atlasShowChristmas() { journey.showChristmasNow() }

@_cdecl("atlas_elapsed")
func atlasElapsed() -> Double { journey.elapsed }

@_cdecl("atlas_shape_elapsed")
func atlasShapeElapsed() -> Double { journey.shapeElapsed }

@_cdecl("atlas_frame")
func atlasFrame(_ delta: Double, _ width: Int32, _ height: Int32, _ backing: Double,
                _ minuteID: Int64, _ year: Int32, _ month: Int32,
                _ day: Int32, _ hour: Int32, _ minute: Int32) -> UnsafeRawPointer {
    let time = AtlasLocalTime(minuteID: minuteID, year: Int(year), month: Int(month),
                              day: Int(day), hour: Int(hour), minute: Int(minute))
    output.pointee = journey.frame(delta: delta, width: Int(width), height: Int(height),
                                        backing: backing, appearance: appearance, localTime: time)
    return UnsafeRawPointer(output)
}
