import SwiftUI

struct BoardView: View {
    @ObservedObject var model: BoardModel
    @ObservedObject private var store = ConfigStore.shared
    @ObservedObject private var editor = LayoutEditor.shared

    var body: some View {
        GeometryReader { g in
            let layout = model.editing ? BoardLayout(model.items, whole: room) : model.layout
            // While editing, the bottom holds the tools, and the options sit at the side.
            let free = model.editing ? CGSize(width: g.size.width, height: g.size.height - 60) : g.size
            let scale = layout.scale(in: free, most: 1.35) * (model.editing ? 1 : min(1, max(0.5, store.config.zoom)))
            ZStack {
                // A click on empty space closes the window.
                Color.black.opacity(store.config.dim + (model.editing ? 0.2 : 0))
                    .contentShape(Rectangle())
                    .onTapGesture { if model.editing { editor.selected = nil } else { Board.shared.close() } }
                if model.items.isEmpty, !model.adding { empty }
                BoardCanvas(items: model.items, shown: model.shown, scale: scale, editing: model.editing) { item, tile in
                    tile
                        .modifier(Ripple(count: model.ripples, delay: model.rippleDelay(item.id)))
                        .transition(.opening(store.config.opening))
                }
                .frame(width: layout.size.width * scale, height: layout.size.height * scale, alignment: .topLeading)
                .scaleEffect(model.leaving ? 1.05 : 1)
                .blur(radius: model.leaving ? 14 : 0)
                .offset(y: model.editing ? -30 : 0)
            }
            .frame(width: g.size.width, height: g.size.height)
            .overlay(alignment: .bottom) { BoardTools(model: model).padding(.bottom, max(10, g.size.height * 0.018)) }
            .overlay(alignment: .trailing) {
                if model.editing, !model.adding, let item = editor.item(editor.selected) {
                    OptionsCard(item: item).padding(28).transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .overlay {
                if model.adding {
                    GallerySheet { model.add(false) }
                        .frame(width: min(1000, g.size.width * 0.8), height: min(720, g.size.height * 0.78))
                        .transition(.scale(scale: 0.96).combined(with: .opacity))
                }
            }
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }

    /// Two more columns and one more row than are used, to drag things into.
    private var room: (w: Int, h: Int) {
        let used = BoardGrid.bounds(model.items)
        return (min(BoardGrid.columns, max(14, used.w + 2)), min(BoardGrid.rows, max(8, used.h + 1)))
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Text("This page is empty").font(.system(size: 22, weight: .semibold))
            Button("Add widgets") { model.edit(true); model.add(true) }.buttonStyle(TileButton())
        }
        .foregroundStyle(.white)
    }
}

/// Under the widgets: the pages, and while editing, the tools.
private struct BoardTools: View {
    @ObservedObject var model: BoardModel
    @ObservedObject private var store = ConfigStore.shared
    @ObservedObject private var editor = LayoutEditor.shared
    @State private var over = false

    var body: some View {
        VStack(spacing: 10) {
            if let note = editor.note {
                Text(note).font(.system(size: 13, weight: .medium)).padding(.horizontal, 14).frame(height: 32).background(.black.opacity(0.6), in: Capsule()).transition(.opacity)
            }
            HStack(spacing: 14) {
                if model.editing {
                    Button { model.add(true) } label: { Label("Add widget", systemImage: "plus") }.buttonStyle(TileButton())
                    Button { editor.arrange() } label: { Label("Nice layout", systemImage: "wand.and.stars") }.buttonStyle(TileButton())
                        .disabled(editor.arranging).opacity(editor.arranging ? 0.5 : 1).help("Put the widgets in order. Click again for another way.")
                    Divider().frame(height: 18)
                    tool("arrow.uturn.backward", "Undo", on: editor.canUndo) { editor.undo() }
                    tool("arrow.uturn.forward", "Redo", on: editor.canRedo) { editor.redo() }
                    Divider().frame(height: 18)
                }
                if editor.pages.count > 1 || model.editing { pages }
                if model.editing {
                    tool("plus.square.on.square", "Add a page", on: editor.pages.count < 9) { editor.addPage() }
                    if editor.pages.count > 1 { tool("trash", "Remove this page", on: true) { editor.removePage(editor.page) } }
                    Divider().frame(height: 18)
                    Button("Done") { model.edit(false) }.buttonStyle(TileButton())
                } else {
                    tool("slider.horizontal.3", "Edit widgets (⌘E)", on: true) { model.edit(true) }
                }
            }
            .padding(.horizontal, model.editing ? 16 : 12).frame(height: model.editing ? 48 : 30)
            .background(.black.opacity(model.editing ? 0.5 : over ? 0.35 : 0), in: Capsule())
            .opacity(model.leaving ? 0 : model.editing || over ? 1 : 0.5)
            .onHover { on in withAnimation(.easeOut(duration: 0.15)) { over = on } }
        }
        .foregroundStyle(.white)
    }

    private var pages: some View {
        HStack(spacing: 2) {
            ForEach(editor.pages.indices, id: \.self) { i in
                let here = i == store.config.page
                Button { editor.go(i) } label: {
                    Group {
                        if editor.pages[i].name.isEmpty {
                            Capsule().fill(.white.opacity(here ? 1 : 0.4)).frame(width: here ? 18 : 7, height: 7)
                        } else {
                            Text(editor.pages[i].name).font(.system(size: 12, weight: here ? .semibold : .regular)).opacity(here ? 1 : 0.6)
                        }
                    }
                    .padding(.horizontal, 5).frame(height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(editor.title(i)).accessibilityLabel(editor.title(i))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: store.config.page)
    }

    private func tool(_ symbol: String, _ help: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 14, weight: .medium)).frame(width: 26, height: 26).contentShape(Rectangle()) }
            .buttonStyle(PressScale()).disabled(!on).opacity(on ? 1 : 0.35).help(help).accessibilityLabel(help)
    }
}

/// The options of the selected widget, beside the board.
private struct OptionsCard: View {
    let item: BoardItem
    @ObservedObject private var editor = LayoutEditor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(item.spec?.title ?? "Widget", systemImage: item.spec?.symbol ?? "questionmark").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { editor.selected = nil } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Close")
            }
            ViewThatFits(in: .vertical) {
                OptionsForm(item: item)
                ScrollView { OptionsForm(item: item) }
            }
            HStack {
                Button("Duplicate") { editor.duplicate(item.id) }
                Spacer()
                Button("Remove", role: .destructive) { editor.remove(item.id) }
            }
        }
        .padding(18).frame(width: 310)
        .background(Color(white: 0.13).opacity(0.96), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 24, y: 8)
        .contentShape(Rectangle()).onTapGesture {}
    }
}

private struct GallerySheet: View {
    let close: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Add a widget").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("Done", action: close).buttonStyle(TileButton())
            }
            .padding(.horizontal, 18).padding(.top, 14)
            Gallery { if LayoutEditor.shared.add($0.id) { LayoutEditor.shared.selected = nil } }
        }
        .background(Color(white: 0.12).opacity(0.97), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 40, y: 14)
        .contentShape(Rectangle()).onTapGesture {}
    }
}

/// How widgets appear. With Reduce Motion, they only fade.
private struct Opening: ViewModifier {
    let style: String
    let away: Double
    @Environment(\.accessibilityReduceMotion) private var calm

    func body(content: Content) -> some View {
        let style = calm ? "fade" : style
        content
            .scaleEffect(style == "focus" ? 1 + 0.16 * away : style == "pop" ? 1 - 0.4 * away : 1)
            .blur(radius: style == "focus" ? 22 * away : 0)
            .offset(y: style == "rise" ? 70 * away : 0)
            .opacity(1 - away)
    }
}

/// Answers ⌘R: the widgets dip and come back one after another. With Reduce Motion they only dim.
private struct Ripple: ViewModifier {
    let count: Int
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var calm

    func body(content: Content) -> some View {
        let calm = calm
        return content.keyframeAnimator(initialValue: 0.0, trigger: count) { view, dip in
            view.scaleEffect(calm ? 1 : 1 - 0.045 * dip).opacity(1 - 0.35 * max(0, dip))
        } keyframes: { _ in
            LinearKeyframe(0, duration: max(0.01, delay))
            CubicKeyframe(1, duration: 0.14)
            SpringKeyframe(0, duration: 0.5, spring: .init(response: 0.4, dampingRatio: 0.6))
        }
    }
}

private extension AnyTransition {
    static func opening(_ style: String) -> AnyTransition { .modifier(active: Opening(style: style, away: 1), identity: Opening(style: style, away: 0)) }
}
