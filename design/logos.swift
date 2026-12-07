import SwiftUI
import AppKit

// Renders Rlogs logo candidates. Usage: swift logos.swift <outDir>
let out = URL(fileURLWithPath: CommandLine.arguments[1])

let blue = Color(red: 0.33, green: 0.62, blue: 0.98)
let green = Color(red: 0.36, green: 0.86, blue: 0.52)
let orange = Color(red: 1.0, green: 0.70, blue: 0.30)
let pink = Color(red: 1.0, green: 0.42, blue: 0.55)
let ink = Color(red: 0.07, green: 0.08, blue: 0.11)

struct Squircle<Content: View>: View {
    let colors: [Color]
    @ViewBuilder let content: Content
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 230, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 230, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.02)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 6)
            content
        }
        .frame(width: 824, height: 824)
        .clipShape(RoundedRectangle(cornerRadius: 230, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 30, y: 18)
        .frame(width: 1024, height: 1024)
    }
}

struct Pulse: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let y = r.midY
        p.move(to: CGPoint(x: r.minX, y: y))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.28, y: y))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.40, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.54, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.66, y: y))
        p.addLine(to: CGPoint(x: r.maxX, y: y))
        return p
    }
}

func R(_ size: CGFloat, _ weight: Font.Weight = .black) -> Text {
    Text("R").font(.system(size: size, weight: weight, design: .rounded))
}

let navy1 = Color(red: 0.14, green: 0.24, blue: 0.52)
let navy2 = Color(red: 0.05, green: 0.08, blue: 0.22)

func arrows(_ size: CGFloat, spacing: CGFloat = 24, horizontal: Bool = false) -> some View {
    let up = Image(systemName: "arrow.up").font(.system(size: size, weight: .heavy)).foregroundStyle(blue)
    let down = Image(systemName: "arrow.down").font(.system(size: size, weight: .heavy)).foregroundStyle(green)
    return Group {
        if horizontal { HStack(spacing: spacing) { up; down } } else { VStack(spacing: spacing) { up; down } }
    }
}

// 2A · original refined: arrows in a ring badge
let logo1 = Squircle(colors: [navy1, navy2]) {
    ZStack {
        R(560).foregroundStyle(.white).offset(x: -70)
        arrows(140, spacing: 20)
            .frame(width: 330, height: 330)
            .background(Circle().fill(navy2))
            .overlay(Circle().strokeBorder(LinearGradient(colors: [blue, green], startPoint: .top, endPoint: .bottom), lineWidth: 14))
            .offset(x: 230, y: 170)
    }
}

// 2B · arrows side by side, no badge, glow
let logo2 = Squircle(colors: [navy1, navy2]) {
    HStack(alignment: .center, spacing: 10) {
        R(560).foregroundStyle(.white)
        VStack(spacing: 0) {
            Image(systemName: "arrow.up").font(.system(size: 170, weight: .black)).foregroundStyle(blue)
                .shadow(color: blue.opacity(0.8), radius: 20).offset(y: -20)
            Image(systemName: "arrow.down").font(.system(size: 170, weight: .black)).foregroundStyle(green)
                .shadow(color: green.opacity(0.8), radius: 20).offset(y: 20)
        }
    }
}

// 2C · blue→green gradient bg, white R + white arrows
let logo3 = Squircle(colors: [Color(red: 0.20, green: 0.45, blue: 0.98), Color(red: 0.10, green: 0.75, blue: 0.55)]) {
    HStack(spacing: 20) {
        R(560).foregroundStyle(.white)
        VStack(spacing: 18) {
            Image(systemName: "arrow.up").font(.system(size: 150, weight: .black))
            Image(systemName: "arrow.down").font(.system(size: 150, weight: .black))
        }
        .foregroundStyle(.white.opacity(0.92))
    }
    .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
}

// 2D · dark bg, gradient R, arrows as small pills
let logo4 = Squircle(colors: [Color(red: 0.12, green: 0.13, blue: 0.18), ink]) {
    HStack(spacing: 30) {
        R(560).foregroundStyle(LinearGradient(colors: [blue, green], startPoint: .topLeading, endPoint: .bottomTrailing))
        VStack(spacing: 30) {
            Image(systemName: "arrow.up").font(.system(size: 90, weight: .black)).foregroundStyle(ink)
                .frame(width: 150, height: 150).background(Circle().fill(blue))
            Image(systemName: "arrow.down").font(.system(size: 90, weight: .black)).foregroundStyle(ink)
                .frame(width: 150, height: 150).background(Circle().fill(green))
        }
    }
}

// 2E · R with ⇅ swap badge (like a notification dot)
let logo5 = Squircle(colors: [navy1, navy2]) {
    ZStack {
        R(600).foregroundStyle(.white).offset(x: -30, y: -10)
        Image(systemName: "arrow.up.arrow.down")
            .font(.system(size: 150, weight: .heavy)).foregroundStyle(.white)
            .frame(width: 300, height: 300)
            .background(Circle().fill(LinearGradient(colors: [blue, green], startPoint: .top, endPoint: .bottom)))
            .overlay(Circle().strokeBorder(navy2, lineWidth: 22))
            .offset(x: 250, y: 250)
    }
}

// 2F · light version
let logo6 = Squircle(colors: [.white, Color(white: 0.88)]) {
    HStack(spacing: 20) {
        R(560).foregroundStyle(navy2)
        VStack(spacing: 18) {
            Image(systemName: "arrow.up").font(.system(size: 150, weight: .black)).foregroundStyle(blue)
            Image(systemName: "arrow.down").font(.system(size: 150, weight: .black)).foregroundStyle(green)
        }
    }
}

@MainActor func png(_ v: some View) -> Data? {
    let r = ImageRenderer(content: v); r.scale = 1
    guard let cg = r.cgImage else { return nil }
    return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
}

MainActor.assumeIsolated {
    let logos: [AnyView] = [AnyView(logo1), AnyView(logo2), AnyView(logo3), AnyView(logo4), AnyView(logo5), AnyView(logo6)]
    let names = ["2A · Ring", "2B · Glow", "2C · Gradient", "2D · Dots", "2E · Badge", "2F · Light"]
    for (i, l) in logos.enumerated() {
        try? png(l.frame(width: 1024, height: 1024))?.write(to: out.appendingPathComponent("logo\(i + 1).png"))
    }
    let sheet = VStack(spacing: 30) {
        Text("Rlogs — variations of #2").font(.system(size: 40, weight: .bold)).foregroundStyle(.white)
        HStack(spacing: 40) {
            ForEach(0..<logos.count, id: \.self) { i in
                VStack(spacing: 14) {
                    logos[i].scaleEffect(0.3).frame(width: 307, height: 307)
                    Text(names[i]).font(.system(size: 30, weight: .semibold)).foregroundStyle(.white)
                    // small size preview (how it looks in Dock/menu)
                    logos[i].scaleEffect(0.0625).frame(width: 64, height: 64)
                }
            }
        }
    }
    .padding(50)
    .background(Color(red: 0.13, green: 0.13, blue: 0.14))
    try? png(sheet)?.write(to: out.appendingPathComponent("sheet.png"))
}
print("done")
