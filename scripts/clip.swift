// Reads and writes only the demo's private clipboard, never the real one.
import AppKit
let board = NSPasteboard(name: .init("CopyAttic-Demo"))
let args = CommandLine.arguments
func picture(_ words: String, _ w: Int, _ h: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(red: 0.93, green: 0.96, blue: 0.94, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
    (words as NSString).draw(at: NSPoint(x: w / 12, y: h / 2), withAttributes: [.font: NSFont.boldSystemFont(ofSize: CGFloat(w) / 14), .foregroundColor: NSColor.black])
    return rep.representation(using: .png, properties: [:])!
}
switch args.count > 1 ? args[1] : "show" {
case "copy": board.clearContents(); board.setString(args[2], forType: .string)
case "private": board.clearContents(); board.setString(args[2], forType: .string); board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
// Draws after emptying the clipboard, as slow apps do. That gap once made CopyAttic miss the copy.
case "image": board.clearContents(); board.setData(picture(args[2], Int(args[3])!, Int(args[4])!), forType: .png)
// A picture file straight onto the clipboard, the way ⌃⇧⌘4 puts a screenshot there.
case "picture": board.clearContents(); board.setData(try! Data(contentsOf: URL(filePath: args[2])), forType: .png)
// macOS lets CopyAttic open a copied file only while the app it was copied from is running, so this stays a while.
case "file":
    board.clearContents(); board.writeObjects(args.dropFirst(3).map { URL(filePath: $0) as NSURL })
    RunLoop.current.run(until: Date() + Double(args[2])!)
case "burst":
    let count = Int(args[2])!, gap = Double(args[3])!
    for i in 1...count { board.clearContents(); board.setString("Rapid copy \(i)", forType: .string); Thread.sleep(forTimeInterval: gap) }
case "big":
    board.clearContents(); board.setString(String(repeating: "Ten megabytes of practice text. ", count: Int(args[2])! * 32_768), forType: .string)
default:
    print("change \(board.changeCount)", (board.types ?? []).map(\.rawValue).joined(separator: ", "))
    let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    if !files.isEmpty { print("files:", files.map { "\($0.lastPathComponent) \((try? Data(contentsOf: $0).count) ?? -1) bytes" }.joined(separator: ", ")) }
    print("text:", (board.string(forType: .string) ?? "none").prefix(300))
}
