import AgentCore
import SwiftUI

struct AlertHistoryView: View {
    @ObservedObject var model: AlertHistoryModel
    @ObservedObject private var store: AlertHistoryStore
    let open: () -> Void
    @FocusState private var isSearching: Bool

    init(model: AlertHistoryModel, open: @escaping () -> Void) {
        self.model = model
        store = model.store
        self.open = open
    }

    var body: some View {
        let entries = model.entries
        let chosen = model.chosenEntry?.id
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                TextField("Search project, tab, kind or text", text: $model.search)
                    .font(.system(size: 13))
                    .inputFace(height: 28)
                    .focused($isSearching)
                Button("Clear", action: model.clear)
                    .buttonStyle(DashboardButtonStyle(kind: .filled))
                    .disabled(store.history.entries.isEmpty)
                    .help("Removes every entry from this list")
            }
            .padding(12)
            Hairline()
            if entries.isEmpty { emptyNote } else { list(entries, chosen: chosen) }
            Hairline()
            footer
        }
        .background(Color(Theme.window))
        .onAppear { isSearching = true }
        .onChange(of: model.timesShown) { _ in isSearching = true }
    }

    @ViewBuilder
    private var emptyNote: some View {
        if store.history.entries.isEmpty {
            EmptyPage(
                symbol: "bell", title: "No notifications yet",
                text: "When Claude needs you or finishes in a tab you cannot see, it is listed here."
            )
        } else {
            EmptyPage(symbol: "magnifyingglass", title: "Nothing matches", text: "Try a project, a tab or other words.")
        }
    }

    private func list(_ entries: [AlertHistory.Entry], chosen: UUID?) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(entries) { entry in
                        AlertHistoryRow(entry: entry, isChosen: entry.id == chosen)
                            .onTapGesture(count: 2) { model.chosen = entry.id; open() }
                            .simultaneousGesture(TapGesture().onEnded { model.chosen = entry.id })
                            .accessibilityAction { model.chosen = entry.id; open() }
                    }
                }
            }
            .onChange(of: model.chosen) { id in if let id { scroll.scrollTo(id) } }
        }
    }

    private var footer: some View {
        HStack {
            if let notice = model.notice {
                Label(notice, systemImage: "exclamationmark.circle").foregroundStyle(Color(Theme.statusPermission))
            } else {
                Text("This list is never saved. It is cleared when the app quits.")
            }
            Spacer()
            Text("↩ opens the tab").accessibilityHidden(true)
        }
        .font(.system(size: 11))
        .foregroundStyle(Color(Theme.mutedText))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct AlertHistoryRow: View {
    let entry: AlertHistory.Entry
    let isChosen: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: entry.kind.symbol)
                .foregroundStyle(Color(entry.kind.color))
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(entry.kind.title).fontWeight(.medium).foregroundStyle(Color(Theme.text))
                    Text(entry.place).foregroundStyle(Color(Theme.mutedText)).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(time).monospacedDigit().foregroundStyle(Color(Theme.mutedText)).fixedSize()
                }
                .lineLimit(1)
                Text(entry.text).foregroundStyle(Color(Theme.codeText)).lineLimit(3)
                if !entry.wasShown {
                    Label("Not shown as a Mac notification", systemImage: "bell.slash")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(Theme.mutedText))
                }
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isChosen ? Color(Theme.selectedTab) : .clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }

    private var time: String {
        let date: Date.FormatStyle.DateStyle = Calendar.current.isDateInToday(entry.date) ? .omitted : .abbreviated
        return entry.date.formatted(date: date, time: .shortened)
    }
}

private extension AlertHistory.Kind {
    var symbol: String {
        switch self {
        case .permission: return "hand.raised.fill"
        case .question: return "questionmark.bubble"
        case .done: return "checkmark.circle"
        case .failed: return "xmark.octagon"
        case .queuePaused: return "pause.circle"
        case .health: return "exclamationmark.circle"
        }
    }

    var color: NSColor {
        switch self {
        case .permission, .queuePaused, .health: return Theme.statusPermission
        case .question: return Theme.statusQuestion
        case .done: return Theme.statusDone
        case .failed: return Theme.statusFailed
        }
    }
}
