import SwiftUI
import AppKit
import NetUnstickCore

struct ReportPreviewView: View {
    @ObservedObject var store: PresentationStore
    let dismiss: () -> Void
    let save: () -> Void
    @State private var copied = false
    @State private var copyFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                StatusIcon(symbol: "doc.text.magnifyingglass", size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.text("report_preview"))
                        .font(.system(.title, design: .rounded, weight: .bold))
                        .accessibilityIdentifier("report.preview")
                    if let session = store.reportSession {
                        Text(session.startedAt.formatted(date: .long, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Label(L10n.text("report_redacted"), systemImage: "lock.shield")
                .labelStyle(StatusLabelStyle())
            ScrollView {
                Text(store.reportText)
                    .font(.body.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(18)
            }
            .accessibilityIdentifier("report.preview.text")
            .statusPanel(contentPadding: 0)
            if copyFailed {
                Text(L10n.text("report_copy_failed")).foregroundStyle(.red)
                    .accessibilityIdentifier("report.copy.error")
            }
            HStack {
                Button {
                    let text = store.reportText
                    let board = CompositionRoot.reportPasteboard
                    board.clearContents()
                    copied = board.setString(text, forType: .string)
                    copyFailed = !copied
                } label: {
                    Label(L10n.text(copied ? "report_copied" : "report_copy"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .disabled(store.reportText.isEmpty)
                .accessibilityIdentifier("report.copy")
                Spacer()
                Button(L10n.text("cancel")) { dismiss() }.accessibilityIdentifier("report.cancel")
                Button(action: save) {
                    Label(L10n.text("save_report"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("report.save")
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(minWidth: 620, idealWidth: 720, minHeight: 470, idealHeight: 560)
        .onChange(of: store.reportText) { _, _ in
            copied = false
            copyFailed = false
        }
    }
}
