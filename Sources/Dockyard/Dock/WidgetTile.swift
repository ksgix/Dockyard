import SwiftUI
import AppKit

/// Common chrome for a dock widget: a rounded tile at icon height that opens a
/// popover with the widget's detail view (or runs `action` instead, if given).
struct WidgetTile<Compact: View, Detail: View>: View {
    let title: String
    var popoverWidth: CGFloat = 320
    var action: (() -> Void)?
    var compact: () -> Compact
    var detail: () -> Detail

    init(
        title: String,
        popoverWidth: CGFloat = 320,
        @ViewBuilder compact: @escaping () -> Compact,
        @ViewBuilder detail: @escaping () -> Detail
    ) {
        self.title = title
        self.popoverWidth = popoverWidth
        self.action = nil
        self.compact = compact
        self.detail = detail
    }

    @ObservedObject private var store = ConfigStore.shared
    @State private var showing = false
    @State private var hovering = false

    var body: some View {
        let h = store.config.iconSize

        compact()
            .frame(minWidth: h * 0.8, minHeight: h, maxHeight: h)
            .padding(.horizontal, 7)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.14 : 0.07))
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.bottom, 6) // line up with app icons, which have a running-dot row
            .onHover { hovering = $0 }
            .help(title)
            .onTapGesture {
                if let action {
                    action()
                } else {
                    NSApp.activate()
                    showing.toggle()
                }
            }
            .popover(isPresented: $showing, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title).font(.headline)
                    detail()
                }
                .padding(14)
                .frame(width: popoverWidth, alignment: .leading)
            }
            .onChange(of: showing) { _, isShowing in
                let s = DockUIState.shared
                s.openPopovers = max(0, s.openPopovers + (isShowing ? 1 : -1))
            }
    }
}

extension WidgetTile where Detail == EmptyView {
    init(title: String, action: @escaping () -> Void, @ViewBuilder compact: @escaping () -> Compact) {
        self.title = title
        self.action = action
        self.compact = compact
        self.detail = { EmptyView() }
    }
}
