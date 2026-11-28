// Tek bir söz için paylaşım görseli üretir:
// cp Tools/QuoteImage.swift /tmp/qi/main.swift && swiftc /tmp/qi/main.swift Sources/Centik/Quotes.swift -o qimg && ./qimg "Söz" "Yazar" 0B3B2E cikti.png
import AppKit
import SwiftUI

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

let a = CommandLine.arguments
MainActor.assumeIsolated {
    let card = QuoteCard(quote: Saying(text: a[1], author: a[2]), background: Color(hex: a[3]))
    let img = card.renderPNG()!
    let png = NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: a[4]))
}
