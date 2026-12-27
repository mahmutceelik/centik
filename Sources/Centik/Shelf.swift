import AppKit
import SwiftUI

/// Çentiğe sürüklenen dosyaları geçici olarak tutar.
@MainActor
final class ShelfStore: ObservableObject {
    @Published var items: [URL] = []

    func add(providers: [NSItemProvider]) {
        for p in providers {
            _ = p.loadObject(ofClass: URL.self) { [weak self] url, _ in
                guard let url else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.items.contains(url) else { return }
                    self.items.append(url)
                }
            }
        }
    }

    func remove(_ url: URL) { items.removeAll { $0 == url } }
    func clear() { items.removeAll() }
}

struct ShelfWidget: View {
    @ObservedObject var shelf: ShelfStore
    var scrolls = true

    var body: some View {
        if shelf.items.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "arrow.down.doc").font(.system(size: 26)).foregroundStyle(.white.opacity(0.4))
                Text(L("Dosyaları buraya bırak", "Drop files here")).font(.system(size: 13, weight: .medium))
                Text(L("Sonra istediğin yere sürükleyip çıkar", "Then drag them out wherever you need"))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        } else {
            HStack(alignment: .top) {
                if scrolls {
                    ScrollView(.horizontal, showsIndicators: false) { itemRow }
                } else {
                    itemRow
                }
                Spacer(minLength: 0)
                Button(L("Temizle", "Clear")) { shelf.clear() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var itemRow: some View {
        HStack(spacing: 10) {
            ForEach(shelf.items, id: \.self) { url in item(url) }
        }
    }

    private func item(_ url: URL) -> some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().frame(width: 52, height: 52)
            Text(url.lastPathComponent)
                .font(.system(size: 10)).lineLimit(2).multilineTextAlignment(.center)
                .frame(width: 76)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button(L("Aç", "Open")) { NSWorkspace.shared.open(url) }
            Button(L("Finder'da Göster", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button(L("Raftan Kaldır", "Remove from Shelf")) { shelf.remove(url) }
        }
    }
}
