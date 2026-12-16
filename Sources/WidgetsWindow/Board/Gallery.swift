// Every widget there is, with made-up data in it, to add to a page.
import SwiftUI

struct Gallery: View {
    /// Adds it, and is told whether there was room.
    var add: (WidgetSpec) -> Void
    @State private var search = ""
    @State private var group: WidgetGroup?

    @ObservedObject private var designs = Designs.shared

    private var all: [WidgetSpec] { designs.all.map { Catalog.spec($0) } + Catalog.all }
    private var found: [WidgetSpec] {
        all.filter { s in
            (group == nil || s.group == group)
                && (search.isEmpty || [s.title, s.about, s.group.rawValue, s.keywords].contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField("Search widgets and apps", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 260)
                Spacer()
                Picker("Group", selection: $group) {
                    Text("All widgets").tag(WidgetGroup?.none)
                    Divider()
                    ForEach(WidgetGroup.allCases.filter { g in all.contains { $0.group == g } }) { Text($0.rawValue).tag(WidgetGroup?.some($0)) }
                }
                .labelsHidden().fixedSize()
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            ScrollView {
                // Lazy: only the ones you can see exist.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 16)], spacing: 16) {
                    ForEach(found) { s in GalleryCard(spec: s) { add(s) } }
                }
                .padding(.horizontal, 18).padding(.bottom, 18)
                if found.isEmpty { Text("Nothing matches “\(search)”.").foregroundStyle(.secondary).padding(40) }
            }
        }
    }
}

private struct GalleryCard: View {
    let spec: WidgetSpec
    let add: () -> Void
    @State private var over = false
    @State private var added = false

    var body: some View {
        Button {
            add()
            withAnimation { added = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { withAnimation { added = false } }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                TileSample(spec: spec).frame(height: 128).frame(maxWidth: .infinity)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: added ? "checkmark" : "plus").font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                            .frame(width: 26, height: 26).background(.white, in: Circle()).opacity(over || added ? 1 : 0).padding(8)
                    }
                Text(spec.title).font(.system(size: 13, weight: .semibold)).padding(.top, 4)
                Text(spec.about).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { on in withAnimation(.easeOut(duration: 0.15)) { over = on } }
        .accessibilityLabel("Add \(spec.title). \(spec.about)")
    }
}

/// One widget with made-up data, as large as fits.
struct TileSample: View {
    let spec: WidgetSpec
    var options: [String: String] = [:]

    var body: some View {
        GeometryReader { g in
            let w = BoardLayout.length(spec.size.w), h = BoardLayout.length(spec.size.h)
            let scale = min((g.size.width - 20) / w, (g.size.height - 20) / h, 1)
            BoardTile(item: BoardItem(id: "sample " + spec.id, kind: spec.id, at: GridRect(x: 0, y: 0, w: spec.size.w, h: spec.size.h), options: options), stores: .sample, still: true)
                .environment(\.unit, scale)
                .frame(width: w * scale, height: h * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(LinearGradient(colors: [Color(red: 0.2, green: 0.25, blue: 0.4), Color(red: 0.42, green: 0.31, blue: 0.42)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
