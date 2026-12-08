import AppKit
let image = NSImage(size: NSSize(width: 680,height: 420))
image.lockFocus()
NSGradient(starting: NSColor(calibratedRed: 0.045,green: 0.055,blue: 0.095,alpha: 1),
           ending: NSColor(calibratedRed: 0.015,green: 0.020,blue: 0.035,alpha: 1))!
    .draw(in: NSRect(x: 0,y: 0,width: 680,height: 420),angle: -90)
func text(_ value: String,y: CGFloat,size: CGFloat,color: NSColor,weight: NSFont.Weight = .regular) {
    let attributes: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize: size,weight: weight),.foregroundColor:color]
    let width = (value as NSString).size(withAttributes: attributes).width
    (value as NSString).draw(at: NSPoint(x: (680-width)/2,y: y),withAttributes: attributes)
}
text("Atlas",y: 338,size: 36,color: .white,weight: .semibold)
text("Jemná vlákna · Nekonečné proměny",y: 308,size: 14,color: .lightGray)
text("→",y: 177,size: 52,color: NSColor(calibratedRed: 0.4,green: 0.8,blue: 0.9,alpha: 1),weight: .light)
text("Přetáhněte aplikaci do složky Aplikace",y: 69,size: 16,color: .white,weight: .medium)
text("Drag the app to Applications",y: 44,size: 14,color: .lightGray)
image.unlockFocus()
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try bitmap.representation(using: .png,properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
