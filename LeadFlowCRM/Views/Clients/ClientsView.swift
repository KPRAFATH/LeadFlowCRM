import SwiftData
import SwiftUI

struct ClientsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(NotificationService.self) private var notificationService
    @Environment(AuthSession.self) private var authSession

    @Query(sort: \Lead.createdAt, order: .reverse) private var leads: [Lead]

    @State private var sortOrder: [KeyPathComparator<Lead>] = [
        KeyPathComparator(\Lead.createdAt, order: .reverse)
    ]

    private var clients: [Lead] {
        leads.filter { $0.isClient && (authSession.currentUser?.canViewLead($0) ?? true) }
    }

    private var filteredClients: [Lead] {
        let query = appState.clientsSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = clients.filter { client in
            if !query.isEmpty && !SearchableLeadPicker.matches(client, query: query) {
                return false
            }
            return true
        }
        return filtered.sorted(using: sortOrder)
    }

    private var selectedClient: Lead? {
        guard let id = appState.selectedClientID else { return nil }
        return clients.first { $0.id == id }
    }

    var body: some View {
        @Bindable var bindableAppState = appState

        HSplitView {
            VStack(spacing: 0) {
                if filteredClients.isEmpty {
                    ContentUnavailableView {
                        Label(
                            clients.isEmpty ? "No Customers Yet" : "No Matching Customers",
                            systemImage: "person.crop.circle.badge.checkmark"
                        )
                    } description: {
                        Text(
                            clients.isEmpty
                                ? "When a prospect closes a sale (or is marked Won), they automatically move here."
                                : "Try adjusting your search query."
                        )
                    } actions: {
                        if clients.isEmpty {
                            Button("Create Sale") {
                                appState.activeSheet = .createSale(nil, markAsWon: true)
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button("Clear Search") {
                                appState.clientsSearchText = ""
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Table(filteredClients, selection: $bindableAppState.selectedClientID, sortOrder: $sortOrder) {
                        TableColumn("Customer", value: \.name) { client in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(client.name)
                                    .font(.body.weight(.medium))
                                if !client.company.isEmpty {
                                    Text(client.company)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .width(min: 120, ideal: 155)

                        TableColumn("Nationality", value: \.nationality) { client in
                            Text(client.nationality.isEmpty ? "—" : client.nationality)
                                .foregroundStyle(client.nationality.isEmpty ? .tertiary : .primary)
                                .lineLimit(1)
                        }
                        .width(min: 85, ideal: 110)

                        TableColumn("Phone", value: \.phoneNumber) { client in
                            Text(client.phoneNumber)
                                .monospacedDigit()
                        }
                        .width(min: 105, ideal: 125)

                        TableColumn("Email", value: \.email) { client in
                            Text(client.email.isEmpty ? "—" : client.email)
                                .foregroundStyle(client.email.isEmpty ? .tertiary : .primary)
                                .lineLimit(1)
                        }
                        .width(min: 120, ideal: 155)

                        TableColumn("Product / Service", value: \.productOrService) { client in
                            Text(client.productOrService.isEmpty ? "—" : client.productOrService)
                                .foregroundStyle(client.productOrService.isEmpty ? .tertiary : .primary)
                                .lineLimit(1)
                        }
                        .width(min: 110, ideal: 145)

                        TableColumn("Total Sales") { client in
                            Text(AEDCurrency.formatFils(client.totalSalesPaise))
                                .monospacedDigit()
                        }
                        .width(min: 95, ideal: 110)

                        TableColumn("Paid") { client in
                            Text(AEDCurrency.formatFils(client.totalPaidPaise))
                                .monospacedDigit()
                                .foregroundStyle(.green)
                        }
                        .width(min: 90, ideal: 105)

                        TableColumn("Balance") { client in
                            Text(AEDCurrency.formatFils(client.remainingBalancePaise))
                                .monospacedDigit()
                                .foregroundStyle(client.remainingBalancePaise > 0 ? .orange : .secondary)
                        }
                        .width(min: 90, ideal: 105)

                        TableColumn("Next Follow-up") { client in
                            if let nextFU = client.sortedFollowUps.first(where: { $0.status == .pending }) {
                                Text(DubaiCalendar.formatDate(nextFU.dueDate))
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(nextFU.isOverdue() ? .red : .secondary)
                            } else {
                                Text("—").foregroundStyle(.tertiary)
                            }
                        }
                        .width(min: 95, ideal: 110)
                    }
                    .contextMenu(forSelectionType: UUID.self) { selectedIDs in
                        if let id = selectedIDs.first, let client = clients.first(where: { $0.id == id }) {
                            Button("Add Sale") {
                                appState.activeSheet = .createSale(client, markAsWon: true)
                            }
                            if let latestSale = client.sortedSales.first {
                                Button(latestSale.invoiceGenerated ? "Invoice" : "Create Invoice") {
                                    appState.activeSheet = .generateInvoice(latestSale)
                                }
                            }
                            Button("Log Call") {
                                appState.activeSheet = .logCall(client)
                            }
                            Button("Add Follow-up") {
                                appState.activeSheet = .addFollowUp(client)
                            }
                        }
                    } primaryAction: { selectedIDs in
                        if let id = selectedIDs.first {
                            appState.selectedClientID = id
                        }
                    }
                }
            }
            .frame(minWidth: 420)

            if let client = selectedClient {
                LeadDetailView(lead: client)
                    .frame(minWidth: 360, idealWidth: 460)
            } else {
                ContentUnavailableView(
                    "Select a Customer",
                    systemImage: "person.text.rectangle",
                    description: Text("Choose a customer from the table to view details, logs, follow-ups, sales, and payments.")
                )
                .frame(minWidth: 340, idealWidth: 440, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Customers")
        .searchable(text: $bindableAppState.clientsSearchText, prompt: "Search customer name, nationality, phone, or email")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.activeSheet = .createSale(nil, markAsWon: true)
                } label: {
                    Label("New Sale", systemImage: "plus")
                }
            }
        }
    }
}
