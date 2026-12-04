import SwiftData
import SwiftUI

struct LeadImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    @State private var selectedFileName: String?
    @State private var parsedTable: ParsedTable?
    @State private var mapping: [LeadImportField: Int] = [:]
    @State private var duplicateMode: DuplicateHandlingMode = .skip
    @State private var errorMessage: String?
    @State private var isLoadingFile = false
    @State private var importResult: ImportExecutionResult?

    private var existingNormalizedPhones: Set<String> {
        let leads = (try? modelContext.fetch(FetchDescriptor<Lead>())) ?? []
        return Set(leads.map(\.normalizedPhone).filter { !$0.isEmpty })
    }

    private var previewRows: [ImportPreviewRow] {
        guard let parsedTable else { return [] }
        return SpreadsheetImportService.buildPreview(
            table: parsedTable,
            mapping: mapping,
            existingNormalizedPhones: existingNormalizedPhones
        )
    }

    private var hasRequiredMappings: Bool {
        mapping[.name] != nil && mapping[.phoneNumber] != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Import Leads from Excel or CSV")
                        .font(.headline)
                    if let selectedFileName {
                        Text("File: \(selectedFileName)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    downloadSampleExcel()
                } label: {
                    Label("Sample Excel (.xlsx)", systemImage: "arrow.down.doc")
                }
                .buttonStyle(.bordered)
                Button("Choose File...") {
                    chooseFile()
                }
                .buttonStyle(.bordered)
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            if isLoadingFile {
                ProgressView("Reading spreadsheet...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let result = importResult {
                resultView(result)
            } else if let table = parsedTable {
                mappingAndPreviewView(table: table)
            } else {
                emptySelectionView
            }

            if let errorMessage {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.red.opacity(0.08))
            }

            Divider()

            HStack {
                if importResult != nil {
                    Button("Import Another File") {
                        importResult = nil
                        parsedTable = nil
                        selectedFileName = nil
                        errorMessage = nil
                        chooseFile()
                    }
                    Spacer()
                    Button("Done") { dismiss() }
                        .buttonStyle(.borderedProminent)
                } else {
                    if parsedTable != nil {
                        Text("\(previewRows.count) rows detected • \(previewRows.filter { $0.validationError != nil }.count) invalid • \(previewRows.filter { $0.isDuplicateInDatabase || $0.isDuplicateInFile }.count) duplicate phone(s)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Import Leads") {
                        runImport()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(parsedTable == nil || !hasRequiredMappings)
                }
            }
            .padding()
        }
        .frame(width: 860, height: 640)
    }

    private var emptySelectionView: some View {
        ContentUnavailableView {
            Label("Select an Excel (.xlsx) or CSV (.csv) File", systemImage: "tablecells.badge.ellipsis")
        } description: {
            Text("Map your spreadsheet columns to LeadFlow CRM fields, preview duplicates and validation issues, and import leads in seconds. Name and Phone Number are required.")
        } actions: {
            HStack(spacing: 10) {
                Button {
                    downloadSampleExcel()
                } label: {
                    Label("Download Sample Excel (.xlsx)", systemImage: "arrow.down.doc")
                }
                .buttonStyle(.bordered)

                Button("Select Spreadsheet File...") {
                    chooseFile()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func mappingAndPreviewView(table: ParsedTable) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupBox("1. Column Mapping & Duplicate Handling") {
                VStack(alignment: .leading, spacing: 10) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 10) {
                        ForEach(LeadImportField.allCases) { field in
                            HStack {
                                Text(field.rawValue)
                                    .font(.callout.weight(field.isRequired ? .semibold : .regular))
                                    .frame(width: 120, alignment: .leading)
                                Picker("", selection: binding(for: field)) {
                                    Text("— Not Mapped —").tag(Optional<Int>.none)
                                    ForEach(table.headers.indices, id: \.self) { idx in
                                        Text(table.headers[idx]).tag(Optional(idx))
                                    }
                                }
                                .labelsHidden()
                            }
                        }
                    }

                    Divider()

                    HStack {
                        Text("When duplicate phone numbers are found:")
                            .font(.callout.weight(.medium))
                        Picker("Duplicate Handling", selection: $duplicateMode) {
                            ForEach(DuplicateHandlingMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 420)
                        Spacer()
                    }
                }
                .padding(6)
            }

            GroupBox("2. Data Preview (First \(min(previewRows.count, 100)) of \(previewRows.count) rows)") {
                if previewRows.isEmpty {
                    Text("No data rows found in this file.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Table(Array(previewRows.prefix(100))) {
                        TableColumn("Row") { row in
                            Text("\(row.rowNumber)")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .width(45)

                        TableColumn("Name") { row in
                            Text(row.name.isEmpty ? "—" : row.name)
                        }

                        TableColumn("Phone") { row in
                            Text(row.phoneNumber.isEmpty ? "—" : row.phoneNumber)
                                .monospacedDigit()
                        }

                        TableColumn("Job / Nationality") { row in
                            let text = [row.job, row.nationality].filter { !$0.isEmpty }.joined(separator: " • ")
                            Text(text.isEmpty ? "—" : text)
                                .lineLimit(1)
                        }

                        TableColumn("Salary") { row in
                            Text(row.salaryFils.map { AEDCurrency.formatFils($0) } ?? "—")
                                .monospacedDigit()
                        }
                        .width(95)

                        TableColumn("Status") { row in
                            LeadStatusBadge(status: row.status)
                        }
                        .width(120)

                        TableColumn("Source") { row in
                            Text(row.leadSource.isEmpty ? "—" : row.leadSource)
                        }

                        TableColumn("Check") { row in
                            if let err = row.validationError {
                                StatusPill(text: err, color: .red)
                            } else if row.isDuplicateInDatabase {
                                StatusPill(text: "Exists in CRM", color: .orange)
                            } else if row.isDuplicateInFile {
                                StatusPill(text: "Dup in file", color: .yellow)
                            } else {
                                StatusPill(text: "Ready", color: .green)
                            }
                        }
                        .width(min: 150, ideal: 210)
                    }
                }
            }
        }
        .padding()
    }

    private func resultView(_ result: ImportExecutionResult) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                SummaryMetricCard(
                    title: "Imported",
                    value: "\(result.importedCount)",
                    icon: "checkmark.circle.fill",
                    tint: .green
                )
                SummaryMetricCard(
                    title: "Updated",
                    value: "\(result.updatedCount)",
                    icon: "arrow.triangle.2.circlepath",
                    tint: .blue
                )
                SummaryMetricCard(
                    title: "Skipped (Duplicates)",
                    value: "\(result.skippedCount)",
                    icon: "forward.fill",
                    tint: .orange
                )
                SummaryMetricCard(
                    title: "Failed",
                    value: "\(result.failedRows.count)",
                    icon: "xmark.octagon.fill",
                    tint: result.failedRows.isEmpty ? .secondary : .red
                )
            }

            if result.failedRows.isEmpty {
                ContentUnavailableView(
                    "All Valid Rows Processed",
                    systemImage: "checkmark.seal.fill",
                    description: Text("No rows failed validation during import.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack {
                    Text("Failed Rows (\(result.failedRows.count))")
                        .font(.headline)
                    Spacer()
                    Button {
                        exportFailedRows(result)
                    } label: {
                        Label("Export Failed Rows (CSV)", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                }

                Table(result.failedRows) {
                    TableColumn("Row") { row in
                        Text("\(row.rowNumber)").monospacedDigit()
                    }
                    .width(55)

                    TableColumn("Error Reason") { row in
                        Text(row.reason).foregroundStyle(.red)
                    }

                    TableColumn("Raw Data") { row in
                        Text(row.rawValues.joined(separator: " | "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding()
    }

    private func binding(for field: LeadImportField) -> Binding<Int?> {
        Binding(
            get: { mapping[field] },
            set: { newValue in
                if let newValue {
                    mapping[field] = newValue
                } else {
                    mapping.removeValue(forKey: field)
                }
            }
        )
    }

    private func chooseFile() {
        errorMessage = nil
        guard let url = MacFilePicker.pickSpreadsheetFile() else { return }
        isLoadingFile = true
        selectedFileName = url.lastPathComponent

        do {
            let table = try SpreadsheetImportService.parseSpreadsheet(url: url)
            if table.headers.isEmpty {
                errorMessage = "The selected file appears to be empty."
                parsedTable = nil
            } else {
                parsedTable = table
                mapping = SpreadsheetImportService.suggestMapping(headers: table.headers)
                importResult = nil
            }
        } catch {
            errorMessage = "Could not read file: \(error.localizedDescription)"
            parsedTable = nil
        }
        isLoadingFile = false
    }

    private func runImport() {
        guard let table = parsedTable else { return }
        guard hasRequiredMappings else {
            errorMessage = "Please map both Name and Phone Number before importing."
            return
        }
        errorMessage = nil
        do {
            let result = try SpreadsheetImportService.executeImport(
                table: table,
                mapping: mapping,
                duplicateMode: duplicateMode,
                context: modelContext
            )
            importResult = result
            appState.showToast("Imported \(result.importedCount) leads, updated \(result.updatedCount), skipped \(result.skippedCount).")
        } catch {
            errorMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    private func exportFailedRows(_ result: ImportExecutionResult) {
        let csv = SpreadsheetImportService.exportFailedRowsCSV(
            headers: result.headers,
            failedRows: result.failedRows
        )
        do {
            if let savedURL = try MacFilePicker.saveCSVFile(
                defaultFileName: "LeadFlow-Failed-Import-Rows.csv",
                content: csv
            ) {
                appState.showToast("Exported failed rows to \(savedURL.lastPathComponent).")
            }
        } catch {
            errorMessage = "Failed to export CSV: \(error.localizedDescription)"
        }
    }

    private func downloadSampleExcel() {
        errorMessage = nil
        let data = ExcelBackupService.generateSampleLeadsXLSX()
        do {
            if let savedURL = try MacFilePicker.saveXLSXFile(
                defaultFileName: "LeadFlow-Sample-Leads.xlsx",
                data: data
            ) {
                appState.showToast("Saved sample Excel template to \(savedURL.lastPathComponent).")
            }
        } catch {
            errorMessage = "Failed to save sample Excel: \(error.localizedDescription)"
        }
    }
}
