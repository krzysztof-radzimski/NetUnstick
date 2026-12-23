import SwiftUI
import NetUnstickCore

struct ActivityView: View {
    @ObservedObject var store: PresentationStore

    var body: some View {
        VStack(spacing: 16) {
            Picker(L10n.text("filter"), selection: $store.filter) {
                Text(L10n.text("all")).tag("all")
                Text(L10n.text("success")).tag("success")
                Text(L10n.text("problems")).tag("problems")
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 480)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .accessibilityIdentifier("activity.filter")

            if store.filteredSessions.isEmpty {
                ContentUnavailableView(L10n.text("no_activity"), systemImage: "clock",
                                       description: Text(L10n.text("no_activity_detail")))
            } else {
                List(store.filteredSessions.reversed(), id: \.id) { session in
                    Section {
                        ForEach(session.entries.indices, id: \.self) { index in
                            activityRow(session.entries[index])
                        }
                    } header: {
                        sessionHeader(session)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 980)
                .padding(.horizontal, 20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(L10n.text("activity"))
    }

    private func sessionHeader(_ session: ActivitySession) -> some View {
        let selected = session.id == store.reportSession?.id
        return Button {
            store.selectSession(session.id)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
                Text(session.startedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.headline)
                Spacer()
                if !selected {
                    Text(L10n.text("select_session")).font(.callout)
                }
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.accentColor.opacity(selected ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("session.\(session.id.uuidString)")
    }

    private func activityRow(_ entry: OperationResult) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.startedAt.formatted(date: .abbreviated, time: .standard))
                if let error = entry.error {
                    Text("\(error.domain) / \(error.code)")
                }
                ForEach(entry.after.values.keys.sorted(by: { $0.rawValue < $1.rawValue }), id: \.rawValue) { key in
                    Text("\(key.rawValue): \(entry.after.values[key] ?? "")")
                }
            }
            .font(.callout.monospaced())
            .textSelection(.enabled)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
        } label: {
            OutcomeLabel(title: PresentationStore.operationTitle(entry.name),
                         outcome: PresentationStore.outcomeTitle(entry.outcome),
                         symbol: entry.outcome.statusSymbol, tone: StatusTone(outcome: entry.outcome))
                .padding(.vertical, 5)
        }
    }
}
