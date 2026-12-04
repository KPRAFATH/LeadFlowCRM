import AppKit
import PDFKit
import SwiftData
import SwiftUI

struct PDFKitPreviewView: NSViewRepresentable {
    let data: Data

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = NSColor.windowBackgroundColor
        return view
    }

    func updateNSView(_ pdfView: PDFView, context: Context) {
        pdfView.document = PDFDocument(data: data)
    }
}

struct InvoicePreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings

    @Query private var sales: [Sale]

    let sale: Sale

    @State private var invoiceNumber = ""
    @State private var descriptionText = ""
    @State private var isEditing = false
    @State private var exportError: String?

    private var pdfData: Data {
        InvoiceGeneratorService.renderInvoicePDF(
            for: sale,
            companyName: settings.companyName,
            companyLogo: settings.companyLogoImage,
            invoiceNumberOverride: invoiceNumber,
            descriptionOverride: descriptionText,
            style: settings.invoiceTemplateStyle,
            accentTheme: settings.invoiceAccentTheme,
            headerTitle: settings.invoiceHeaderTitle,
            showLogo: settings.invoiceShowLogo,
            bankDetails: settings.invoiceBankDetails,
            footerNotes: settings.invoiceFooterNotes
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(sale.invoiceGenerated ? "Invoice • \(invoiceNumber)" : "Create Invoice")
                    .font(.headline)

                Spacer()

                if sale.invoiceGenerated {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            isEditing.toggle()
                        }
                    } label: {
                        Label(isEditing ? "Hide Edit" : "Edit", systemImage: isEditing ? "checkmark.circle" : "pencil")
                    }
                    .buttonStyle(.bordered)
                }

                Button("Close") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            if isEditing {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Invoice Number")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            TextField("INV-2026-0001", text: $invoiceNumber)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 170)
                            Button("Auto") {
                                invoiceNumber = InvoiceGeneratorService.suggestedInvoiceNumber(existingSales: sales, prefix: settings.invoicePrefix)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Description")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Description / Service", text: $descriptionText)
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .trailing, spacing: 4) {
                        Text(" ")
                            .font(.caption)
                        Button(sale.invoiceGenerated ? "Save Changes" : "Save Draft") {
                            saveInvoiceDetails(markGenerated: sale.invoiceGenerated)
                            if sale.invoiceGenerated {
                                isEditing = false
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)

                Divider()
            }

            if let exportError {
                Text(exportError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
            }

            PDFKitPreviewView(data: pdfData)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack {
                Text(sale.lead?.name ?? "Unknown Customer")
                    .font(.callout.weight(.medium))
                Text("• \(AEDCurrency.formatFils(sale.totalAmountPaise))")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Spacer()

                if !sale.invoiceGenerated {
                    Button {
                        createInvoice()
                    } label: {
                        Label("Create Invoice", systemImage: "checkmark.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }

                Button {
                    printInvoice()
                } label: {
                    Label("Print...", systemImage: "printer")
                }
                .buttonStyle(.bordered)

                if sale.invoiceGenerated {
                    Button {
                        savePDF()
                    } label: {
                        Label("Save PDF...", systemImage: "arrow.down.doc.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button {
                        savePDF()
                    } label: {
                        Label("Save PDF...", systemImage: "arrow.down.doc.fill")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding()
        }
        .frame(width: 780, height: 780)
        .onAppear {
            invoiceNumber = sale.invoiceNumber.isEmpty
                ? InvoiceGeneratorService.resolvedInvoiceNumber(for: sale)
                : sale.invoiceNumber
            descriptionText = InvoiceGeneratorService.resolvedDescription(for: sale)
            isEditing = !sale.invoiceGenerated
        }
    }

    private func saveInvoiceDetails(markGenerated: Bool) {
        let trimmedNo = invoiceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDesc = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        sale.invoiceNumber = trimmedNo.isEmpty ? InvoiceGeneratorService.resolvedInvoiceNumber(for: sale) : trimmedNo
        sale.notes = trimmedDesc
        if markGenerated && !sale.invoiceGenerated {
            sale.invoiceGenerated = true
            sale.invoiceGeneratedAt = Date()
        }
        for payment in sale.payments where payment.invoiceNumber.isEmpty {
            payment.invoiceNumber = sale.invoiceNumber
        }
        try? modelContext.save()
        if markGenerated {
            appState.showToast("Invoice \(sale.invoiceNumber) saved.")
        } else {
            appState.showToast("Invoice draft updated.")
        }
    }

    private func createInvoice() {
        saveInvoiceDetails(markGenerated: true)
        withAnimation(.easeInOut(duration: 0.15)) {
            isEditing = false
        }
    }

    private func savePDF() {
        exportError = nil
        saveInvoiceDetails(markGenerated: true)
        isEditing = false
        let safeNo = sale.invoiceNumber.replacingOccurrences(of: "/", with: "-")
        let fileName = safeNo.isEmpty ? "LeadFlow-Invoice.pdf" : "\(safeNo).pdf"
        do {
            if let url = try MacFilePicker.savePDFFile(defaultFileName: fileName, data: pdfData) {
                appState.showToast("Saved invoice PDF to \(url.lastPathComponent).")
            }
        } catch {
            exportError = "Failed to save PDF: \(error.localizedDescription)"
        }
    }

    private func printInvoice() {
        saveInvoiceDetails(markGenerated: true)
        isEditing = false
        guard let document = PDFDocument(data: pdfData) else { return }
        let printInfo = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .fit
        if let printOp = document.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: true) {
            printOp.runModal(for: NSApp.keyWindow ?? NSApp.windows.first ?? NSWindow(), delegate: nil, didRun: nil, contextInfo: nil)
        }
    }
}
