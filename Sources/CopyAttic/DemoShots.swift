#if DEMO
import AppKit
import CopyAtticCore
import SwiftUI

/// Made-up screenshots for the demo app: everything on them is invented and drawn here.
@MainActor
enum DemoShots {
    struct Shot {
        let app: (id: String, name: String)
        /// How long ago it seems to have been taken, in seconds.
        let ago: Double
        let png: Data
        let image: NSImage
    }

    private static let safari = ("com.apple.Safari", "Safari"), notes = ("com.apple.Notes", "Notes")

    static let ticket = shot(TicketPicture(), safari, 0)
    static let older = [
        shot(WeatherCard(), ("com.apple.weather", "Weather"), 1_500),
        shot(ListCard(), notes, 2 * 3_600),
        shot(ChartCard(), ("com.apple.iWork.Numbers", "Numbers"), 5 * 3_600),
        shot(CodeCard(), ("com.apple.Terminal", "Terminal"), 26 * 3_600),
        shot(RecipeCard(), safari, 3 * 86_400),
    ]

    private static func shot<Card: View>(_ view: Card, _ app: (String, String), _ ago: Double) -> Shot {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
        renderer.scale = 3
        let picture = renderer.cgImage!
        let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])!
        return Shot(app: app, ago: ago, png: png, image: NSImage(cgImage: picture, size: NSSize(width: picture.width / 3, height: picture.height / 3)))
    }

    static func draft(_ shot: Shot) -> ClipDraft {
        ClipDraft(payload: ClipPayload(kind: .image, image: shot.png), thumbnail: ImageTools.thumbnail(for: shot.png),
                  width: Int(shot.image.size.width * 3), height: Int(shot.image.size.height * 3), sourceID: shot.app.id, sourceName: shot.app.name, isScreenshot: true)
    }
}

/// What the page in the screenshot scene shows, and what gets photographed.
struct TicketCard: View {
    static let size = CGSize(width: 440, height: 208)

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 13) {
                Text("BUS TICKET").font(.system(size: 11, weight: .bold)).tracking(1.6).opacity(0.75)
                Text("Kathmandu to Pokhara").font(.system(size: 25, weight: .bold))
                HStack(spacing: 26) {
                    field("Date", "Fri 2 Jan")
                    field("Leaves", "7:00 AM")
                    field("Seat", "14A")
                }
            }
            .foregroundStyle(.white).padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Color(red: 0.36, green: 0.20, blue: 0.48), Color(red: 0.77, green: 0.33, blue: 0.38)], startPoint: .topLeading, endPoint: .bottomTrailing))
            VStack(spacing: 10) {
                HStack(spacing: 3) {
                    ForEach(Array([3.0, 1.5, 4, 2, 1.5, 3, 5, 1.5, 2, 4, 1.5, 3].enumerated()), id: \.offset) { Rectangle().fill(.black.opacity(0.85)).frame(width: $1) }
                }
                .frame(height: 112)
                Text("EX-7421").font(.system(size: 15, weight: .semibold)).foregroundStyle(.black.opacity(0.8))
            }
            .frame(width: 112).frame(maxHeight: .infinity).background(Color(red: 1, green: 0.96, blue: 0.88))
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(.rect(cornerRadius: 16))
    }

    private func field(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.system(size: 11)).opacity(0.75)
            Text(value).font(.system(size: 17, weight: .semibold))
        }
    }
}

private struct TicketPicture: View {
    var body: some View { TicketCard().padding(14).background(.white) }
}

private struct WeatherCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Pokhara this morning").font(.system(size: 18, weight: .semibold))
            HStack(alignment: .top) {
                Text("18°").font(.system(size: 76, weight: .light))
                Spacer()
                Image(systemName: "sun.max.fill").font(.system(size: 52)).foregroundStyle(.yellow).padding(.top, 16)
            }
            Text("Clear until evening").font(.system(size: 15))
        }
        .foregroundStyle(.white).padding(24).frame(width: 340, height: 214)
        .background(LinearGradient(colors: [Color(red: 0.16, green: 0.45, blue: 0.80), Color(red: 0.47, green: 0.75, blue: 0.93)], startPoint: .top, endPoint: .bottom))
    }
}

private struct ListCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("Packing for the trip").font(.system(size: 21, weight: .bold))
            ForEach(["Rain jacket", "Camera and charger", "Snacks for the bus", "Good walking shoes"], id: \.self) {
                Label($0, systemImage: $0.hasPrefix("G") ? "circle" : "checkmark.circle.fill")
            }
            .font(.system(size: 16))
        }
        .foregroundStyle(.black.opacity(0.85)).tint(.orange).padding(24).frame(width: 340, height: 230, alignment: .topLeading)
        .background(Color(red: 1, green: 0.93, blue: 0.66))
    }
}

private struct ChartCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Steps walked this week").font(.system(size: 19, weight: .bold)).foregroundStyle(.black.opacity(0.85))
            HStack(alignment: .bottom, spacing: 16) {
                ForEach(Array(zip(["M", "T", "W", "T", "F", "S", "S"], [62.0, 88, 54, 104, 76, 132, 118]).enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 5).fill(index == 5 ? Color(red: 0.94, green: 0.60, blue: 0.24) : Color(red: 0.48, green: 0.33, blue: 0.64)).frame(width: 34, height: day.1)
                        Text(day.0).font(.system(size: 13)).foregroundStyle(.black.opacity(0.6))
                    }
                }
            }
        }
        .padding(24).frame(width: 400, height: 250).background(.white)
    }
}

private struct CodeCard: View {
    var body: some View {
        Text("$ echo \"Hello from the attic\"\nHello from the attic\n$ date\nWed 30 Dec 2026\n$ ")
            .font(.system(size: 17, design: .monospaced)).lineSpacing(7).foregroundStyle(Color(red: 0.63, green: 0.93, blue: 0.70))
            .padding(24).frame(width: 420, height: 210, alignment: .topLeading).background(Color(red: 0.09, green: 0.10, blue: 0.13))
    }
}

private struct RecipeCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Grandma\u{2019}s momo recipe").font(.system(size: 21, weight: .bold))
            Text("Flour, water, a pinch of salt\nCabbage, onion, ginger\nTimur and coriander\nSteam for 12 minutes").font(.system(size: 16)).lineSpacing(8)
        }
        .foregroundStyle(Color(red: 0.32, green: 0.15, blue: 0.11)).padding(24).frame(width: 340, height: 220, alignment: .topLeading)
        .background(Color(red: 0.99, green: 0.87, blue: 0.78))
    }
}

/// A desktop full of screenshot files, the way it looks when nobody has tidied up.
struct DeskView: View {
    struct File: Identifiable { let id: Int; let spot: CGPoint }
    let files: [File]

    /// Enough of them to look like a mess, but the same mess every time.
    static let mess: [File] = (0..<26).map { index in
        let (column, row) = (index % 7, index / 7)
        return File(id: index, spot: CGPoint(x: 84 + Double(column) * 132 + Double(index * 37 % 41) - 20, y: 100 + Double(row) * 138 + Double(index * 53 % 47) - 23))
    }

    var body: some View {
        let shots = [DemoShots.ticket] + DemoShots.older
        ZStack {
            ForEach(files) { file in
                VStack(spacing: 5) {
                    Image(nsImage: shots[file.id * 5 % shots.count].image).resizable().aspectRatio(contentMode: .fit).frame(width: 92, height: 58)
                        .clipShape(.rect(cornerRadius: 3)).overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.9), lineWidth: 2) }
                        .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
                    Text("Screenshot 2026-12\n-\(30 - file.id / 3) at \(1 + file.id * 5 % 12).\(10 + file.id * 17 % 49)").font(.system(size: 11, weight: .medium)).multilineTextAlignment(.center).lineLimit(2)
                        .foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 2, y: 1)
                }
                .transition(.scale(scale: 0.4).combined(with: .opacity))
                .position(file.spot)
            }
        }
    }
}

/// A page being photographed: the part that is chosen, then the small preview macOS shows in the corner.
struct ShotPageView: View {
    let page: DemoStage.ShotPage
    static let origin = CGPoint(x: 190, y: 84)
    static let size = CGSize(width: 580, height: 400)
    /// Where the chosen part begins and ends, on the stage.
    static let area = CGRect(x: 246, y: 174, width: TicketCard.size.width + 28, height: TicketCard.size.height + 28)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            window.offset(x: Self.origin.x, y: Self.origin.y)
            if let area = page.area {
                Rectangle().fill(.black.opacity(0.22)).overlay { Rectangle().strokeBorder(.white, lineWidth: 1.5) }
                    .frame(width: area.width, height: area.height).offset(x: area.minX, y: area.minY)
            }
            if page.showsPreview {
                Image(nsImage: DemoShots.ticket.image).resizable().aspectRatio(contentMode: .fit).frame(width: 214)
                    .padding(5).background(.white, in: .rect(cornerRadius: 9)).shadow(color: .black.opacity(0.45), radius: 16, y: 8)
                    .offset(x: 960 - 224 - 22, y: 620 - 130 - 26)
                    .transition(.asymmetric(insertion: .scale(scale: 0.6, anchor: .bottomTrailing).combined(with: .opacity), removal: .offset(x: 270)))
            }
        }
    }

    private var window: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach([Color(red: 1, green: 0.37, blue: 0.35), Color(red: 1, green: 0.74, blue: 0.2), Color(red: 0.2, green: 0.78, blue: 0.3)], id: \.self) { Circle().fill($0).frame(width: 12) }
                Text("example.com/ticket").font(.system(size: 13)).foregroundStyle(.black.opacity(0.6))
                    .frame(maxWidth: .infinity).frame(height: 26).background(.black.opacity(0.07), in: .rect(cornerRadius: 7)).padding(.horizontal, 60)
            }
            .padding(.horizontal, 14).frame(height: 44).background(Color(white: 0.95))
            ZStack(alignment: .topLeading) {
                Color.white
                Text("Your booking").font(.system(size: 20, weight: .bold)).foregroundStyle(.black.opacity(0.85)).offset(x: 72, y: 12)
                TicketCard().offset(x: 70, y: 60)
                Text("Show this at the bus park. Doors close five minutes before.").font(.system(size: 13)).foregroundStyle(.black.opacity(0.55)).offset(x: 72, y: 300)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(.rect(cornerRadius: 12))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 14)
    }
}
#endif
