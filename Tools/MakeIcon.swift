// Çentik uygulama simgesini çizer: swiftc Tools/MakeIcon.swift -o /tmp/mkicon && /tmp/mkicon out.png
import AppKit
import SwiftUI

struct Icon: View {
    var body: some View {
        let S: CGFloat = 1024
        ZStack {
            // macOS simge ızgarası: 824pt içerik, köşe ~185
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.16, green: 0.10, blue: 0.36),
                                              Color(red: 0.05, green: 0.08, blue: 0.22)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: 185, style: .continuous)
                        .fill(RadialGradient(colors: [Color(red: 1.0, green: 0.45, blue: 0.55).opacity(0.55), .clear],
                                             center: UnitPoint(x: 0.5, y: 0.0), startRadius: 10, endRadius: 520))
                )
                .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 4))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.35), radius: 20, y: 12)

            // Ekran çerçevesi
            RoundedRectangle(cornerRadius: 60, style: .continuous)
                .strokeBorder(Color.white.opacity(0.9), lineWidth: 26)
                .frame(width: 600, height: 440)
                .offset(y: 40)

            // Açılmış çentik: ekranın üst kenarından sarkan siyah kapsül
            ZStack {
                UnevenRoundedRectangle(bottomLeadingRadius: 70, bottomTrailingRadius: 70, style: .continuous)
                    .fill(Color.black)
                    .frame(width: 360, height: 150)
                HStack(spacing: 16) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [Color(red: 0.2, green: 0.85, blue: 0.95), Color(red: 0.25, green: 0.4, blue: 1.0)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 70, height: 70)
                    Spacer().frame(width: 60)
                    HStack(alignment: .center, spacing: 12) {
                        ForEach([0.5, 0.85, 1.0, 0.7, 0.45], id: \.self) { h in
                            Capsule().fill(Color(red: 1.0, green: 0.55, blue: 0.65))
                                .frame(width: 13, height: 80 * h)
                        }
                    }
                }
                .offset(y: 6)
            }
            .offset(y: 40 - 220 + 13 + 75 - 13)
        }
        .frame(width: S, height: S)
    }
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
MainActor.assumeIsolated {
    let r = ImageRenderer(content: Icon())
    r.scale = 1
    let png = NSBitmapImageRep(data: r.nsImage!.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: out))
}
