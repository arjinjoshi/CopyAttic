// Draws the picture behind the disk image and writes the .DS_Store file that tells Finder where the icons go.
//   dmg-layout picture <out.tiff>
//   dmg-layout layout <mounted volume>
import AppKit

let size = NSSize(width: 600, height: 400)

func picture(to path: String) {
    let image = NSImage(size: size)
    for scale in [1, 2] {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGradient(starting: NSColor(red: 1, green: 0.965, blue: 0.9, alpha: 1), ending: NSColor(red: 0.97, green: 0.87, blue: 0.75, alpha: 1))!
            .draw(in: NSRect(origin: .zero, size: size), angle: -90)
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 262, y: 215)); arrow.line(to: NSPoint(x: 338, y: 215))
        arrow.move(to: NSPoint(x: 316, y: 237)); arrow.line(to: NSPoint(x: 338, y: 215)); arrow.line(to: NSPoint(x: 316, y: 193))
        arrow.lineWidth = 7; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
        NSColor(red: 0.88, green: 0.6, blue: 0.24, alpha: 1).setStroke()
        arrow.stroke()
        image.addRepresentation(rep)
    }
    try! image.tiffRepresentation(using: .lzw, factor: 0)!.write(to: URL(filePath: path))
}

/// Finder still wants the picture as an old alias record. The call for making one is only reachable by name.
func alias(for path: String) -> Data {
    typealias MakeRef = @convention(c) (UnsafePointer<CChar>, UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Int32
    typealias NewAlias = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer, UnsafeMutablePointer<UnsafeMutablePointer<UnsafeRawPointer>?>) -> Int16
    typealias HandleSize = @convention(c) (UnsafeRawPointer) -> Int
    let library = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_NOW)
    let makeRef = unsafeBitCast(dlsym(library, "FSPathMakeRef"), to: MakeRef.self)
    let newAlias = unsafeBitCast(dlsym(library, "FSNewAlias"), to: NewAlias.self)
    let handleSize = unsafeBitCast(dlsym(library, "GetHandleSize"), to: HandleSize.self)
    let ref = UnsafeMutableRawPointer.allocate(byteCount: 80, alignment: 8)
    defer { ref.deallocate() }
    precondition(makeRef(path, ref, nil) == 0, "no such file: \(path)")
    var handle: UnsafeMutablePointer<UnsafeRawPointer>?
    precondition(newAlias(nil, ref, &handle) == 0 && handle != nil, "could not make an alias")
    return Data(bytes: handle!.pointee, count: handleSize(UnsafeRawPointer(handle!)))
}

extension Data {
    mutating func add(_ value: UInt32) { Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) } }
    mutating func pad(to count: Int) { append(Data(count: Swift.max(0, count - self.count))) }
}

func record(_ name: String, _ code: String, blob: Data) -> Data {
    var data = Data()
    data.add(UInt32(name.utf16.count))
    for unit in name.utf16 { Swift.withUnsafeBytes(of: unit.bigEndian) { data.append(contentsOf: $0) } }
    data.append(Data((code + "blob").utf8))
    data.add(UInt32(blob.count))
    return data + blob
}

func place(_ name: String, _ x: UInt32, _ y: UInt32) -> Data {
    var spot = Data()
    for value in [x, y, 0xFFFF_FFFF, 0xFFFF_0000] { spot.add(value) }
    return record(name, "Iloc", blob: spot)
}

func layout(volume: String) throws {
    func plist(_ value: [String: Any]) throws -> Data { try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0) }
    let window = try plist(["ShowStatusBar": false, "ShowToolbar": false, "ShowTabView": false, "ShowPathbar": false, "ShowSidebar": false,
                            "ContainerShowSidebar": false, "WindowBounds": "{{300, 240}, {\(Int(size.width)), \(Int(size.height) + 28)}}"])
    let background = volume + "/.background/background.tiff"
    let icons = try plist(["viewOptionsVersion": 1, "backgroundType": 2, "backgroundImageAlias": alias(for: background),
                           "backgroundColorRed": 1.0, "backgroundColorGreen": 1.0, "backgroundColorBlue": 1.0,
                           "iconSize": 112.0, "textSize": 13.0, "gridSpacing": 100.0, "gridOffsetX": 0.0, "gridOffsetY": 0.0,
                           "labelOnBottom": true, "showIconPreview": false, "showItemInfo": false, "arrangeBy": "none"])
    let bookmark = try URL(filePath: background).bookmarkData()
    // Sorted by name, then by code, as Finder expects.
    let records = [record(".", "bwsp", blob: window), record(".", "icvp", blob: icons), record(".", "pBBk", blob: bookmark),
                   place("Applications", 440, 185), place("CopyAttic.app", 160, 185)]

    // One page holds every record. Blocks: 0 is the index, 1 the header, 2 the page. Sizes are powers of two.
    var page = Data(); page.add(0); page.add(UInt32(records.count)); records.forEach { page.append($0) }
    let pageBits = max(12, Int(ceil(log2(Double(page.count)))))
    let pageStart = 1 << pageBits
    page.pad(to: 1 << pageBits)
    var header = Data(); [2, 0, UInt32(records.count), 1, 0x1000].forEach { header.add($0) }; header.pad(to: 32)
    var index = Data(); index.add(3); index.add(0)
    [UInt32(2048 | 11), UInt32(64 | 5), UInt32(pageStart | pageBits)].forEach { index.add($0) }
    index.pad(to: 8 + 256 * 4)
    index.add(1); index.append(4); index.append(Data("DSDB".utf8)); index.add(1)
    // Every gap between the blocks has to be listed as free.
    var free = [[UInt32]](repeating: [], count: 32)
    var position = 96
    func release(upTo end: Int) {
        while position < end {
            var bits = 5
            while position % (1 << (bits + 1)) == 0, position + (1 << (bits + 1)) <= end { bits += 1 }
            free[bits].append(UInt32(position)); position += 1 << bits
        }
    }
    free[5].append(32)
    position = 96; release(upTo: 2048); position = 4096; release(upTo: pageStart)
    for list in free { index.add(UInt32(list.count)); list.forEach { index.add($0) } }
    index.pad(to: 2048)

    var file = Data(); file.add(1); file.append(Data("Bud1".utf8)); [2048, 2048, 2048].forEach { file.add($0) }
    file.append(Data([0, 0, 0x10, 0x0C, 0, 0, 0, 0x87, 0, 0, 0x20, 0x0B, 0, 0, 0, 0]))
    file.pad(to: 4 + 64); file.append(header); file.pad(to: 4 + 2048); file.append(index); file.pad(to: 4 + pageStart); file.append(page)
    try file.write(to: URL(filePath: volume + "/.DS_Store"))
}

switch CommandLine.arguments[1] {
case "picture": picture(to: CommandLine.arguments[2])
default: try layout(volume: CommandLine.arguments[2])
}
