import SwiftUI

// Quick Actions: type a few letters of anything the app can do and press Return.
enum QuickActions {
    private static var panel: KeyPanel?
    static func toggle() {
        if let p = panel, p.isVisible { p.orderOut(nil); return }
        let p = KeyPanel.make(size: NSSize(width: 560, height: 430), QuickActionsView(state: ListState()))
        panel = p
        p.present()
    }
    static func run(_ c: Command) {
        panel?.orderOut(nil)
        var recent = Pref.d.stringArray(forKey: "recentActions") ?? []
        recent.removeAll { $0 == c.id }
        Pref.set(Array(([c.id] + recent).prefix(5)), "recentActions")
        DispatchQueue.main.async(execute: c.run)  // after the panel has given the keyboard back
    }

    // Best matches first. With nothing typed: the last ones used, then the rest in order.
    static func matches(_ query: String, recent: [String] = []) -> [Command] {
        let all = Commands.all.filter { $0.id != "quick" }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else {
            let first = recent.compactMap { id in all.first { $0.id == id } }
            return first + all.filter { !recent.contains($0.id) }
        }
        return all.enumerated().compactMap { i, c in score(q, c.title + " " + c.group.rawValue).map { (c, $0, i) } }
            .sorted { ($0.1, -$0.2) > ($1.1, -$1.2) }.map(\.0)
    }

    // 3: starts with it. 2: every typed word starts a word. 1: contains it. 0: the letters appear in order from
    // word starts ("lh" finds Left Half). nil: no match.
    static func score(_ query: String, _ text: String) -> Int? {
        let fold = { (s: String) in s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let q = fold(query), t = fold(text)
        if t.hasPrefix(q) { return 3 }
        let words = t.split { !$0.isLetter && !$0.isNumber }
        if q.split(separator: " ").allSatisfy({ part in words.contains { $0.hasPrefix(part) } }) { return 2 }
        if t.contains(q) { return 1 }
        return String(words.compactMap(\.first)).contains(q) ? 0 : nil
    }
}

struct QuickActionsView: View {
    @ObservedObject var state: ListState
    @ObservedObject var commands = Commands.shared
    private let recent = Pref.d.stringArray(forKey: "recentActions") ?? []
    private var list: [Command] { QuickActions.matches(state.query, recent: recent) }

    init(state: ListState) { self.state = state }

    var body: some View {
        let list = self.list
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 18)).foregroundStyle(.secondary)
                SearchField(placeholder: "What do you want to do?", state: state, count: { self.list.count }) {
                    let l = self.list
                    if l.indices.contains(state.selected) { QuickActions.run(l[state.selected]) }
                }
            }
            .padding(.horizontal, 18).frame(height: 56)
            Divider()
            if list.isEmpty {
                Spacer(); Text("Nothing matches “\(state.query)”").foregroundStyle(.secondary); Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                                row(c, on: i == state.selected).id(c.id).onTapGesture { QuickActions.run(c) }
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: state.selected) { i in if list.indices.contains(i) { proxy.scrollTo(list[i].id) } }
                }
            }
        }
        .background(.regularMaterial)
    }

    private func row(_ c: Command, on: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: c.symbol).frame(width: 24)
            Text(c.title)
            Spacer()
            Text(commands.shortcut(c)?.label ?? c.group.rawValue).foregroundStyle(on ? Color.white.opacity(0.8) : .secondary)
        }
        .padding(.horizontal, 12).frame(height: 36)
        .foregroundStyle(on ? Color.white : .primary)
        .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.accentColor : .clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}
