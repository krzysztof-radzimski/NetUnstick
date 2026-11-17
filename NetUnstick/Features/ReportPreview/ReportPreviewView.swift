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
            Text(L10n.text("report_preview")).font(.title.bold()).accessibilityIdentifier("report.preview")
            Text(L10n.text("report_redacted")).foregroundStyle(.secondary)
            ScrollView { Text(store.reportText).font(.body.monospaced()).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding() }
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityIdentifier("report.preview.text")
            if copyFailed {
                Text(L10n.text("report_copy_failed")).foregroundStyle(.red)
                    .accessibilityIdentifier("report.copy.error")
            }
            HStack {
                Button {
                    let text = store.reportText
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(text, forType: .string)
                    copyFailed = !copied
                } label: {
                    Label(L10n.text(copied ? "report_copied" : "report_copy"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .disabled(store.reportText.isEmpty)
                .accessibilityIdentifier("report.copy")
                Spacer()
                Button(L10n.text("cancel")) { dismiss() }.accessibilityIdentifier("report.cancel")
                Button(L10n.text("save_report")) { save() }
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("report.save")
            }
        }.padding(28).frame(width: 650, height: 520)
        .onChange(of: store.reportText) { _, _ in
            copied = false
            copyFailed = false
        }
    }
}
