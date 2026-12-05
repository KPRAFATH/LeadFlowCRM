import SwiftData
import SwiftUI

struct ProspectsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(NotificationService.self) private var notificationService
    @Environment(AuthSession.self) private var authSession

    @Query(sort: \Lead.lastContactedAt, order: .reverse) private var leads: [Lead]

    @State private var sortOrder: [KeyPathComparator<Lead>] = [
        KeyPathComparator(\Lead.createdAt, order: .reverse)
    ]

    private var prospects: [Lead] {
        leads.filter { $0.isProspect && (authSession.currentUser?.canViewLead($0) ?? true) }
    }

    private var filteredProspects: [Lead] {
        let query = appState.prospectsSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = prospects.filter { prospect in
            if prospect.prospectStage != appState.prospectsSectionTab {
                return false
            }
            if let statusFilter = appState.prospectsStatusFilter, prospect.status != statusFilter {
                return false
            }
            if !query.isEmpty && !SearchableLeadPicker.matches(prospect, query: query) {
                return false
            }
            return true
        }
        return filtered.sorted(using: sortOrder)
    }

    private var selectedProspect: Lead? {
        guard let id = appState.selectedProspectID else { return nil }
        return prospects.first { $0.id == id }
    }

    var body: some View {
        @Bindable var bindableAppState = appState

        Group {
            if let prospect = selectedProspect {
                LeadDetailView(lead: prospect) {
                    appState.selectedProspectID = nil
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Picker("", selection: $bindableAppState.prospectsSectionTab) {
                            ForEach(ProspectStage.allCases) { stage in
                                Text(stage.rawValue).tag(stage)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 4)
                    .background(.bar)

                    HStack(spacing: 12) {
                        Picker("Status", selection: $bindableAppState.prospectsStatusFilter) {
                            Text("All Prospects").tag(Optional<LeadStatus>.none)
                            Text(LeadStatus.contacted.rawValue).tag(Optional(LeadStatus.contacted))
                            Text(LeadStatus.followUp.rawValue).tag(Optional(LeadStatus.followUp))
                        }
                        .frame(maxWidth: 190)

                        Spacer()

                        if appState.prospectsStatusFilter != nil || !appState.prospectsSearchText.isEmpty {
                            Button("Reset") {
                                appState.prospectsStatusFilter = nil
                                appState.prospectsSearchText = ""
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.bar)

                    Divider()

                    if filteredProspects.isEmpty {
                        ContentUnavailableView {
                            Label(
                                prospects.isEmpty ? "No Prospects Yet" : "No Matching Prospects",
                                systemImage: "person.crop.circle.badge.clock"
                            )
                        } description: {
                            Text(
                                prospects.isEmpty
                                    ? "When a lead is moved to Prospects, they appear here. Closing a sale moves them to Customers."
                                    : "Try adjusting your search query or filters."
                            )
                        } actions: {
                            if prospects.isEmpty {
                                Button("Go to Leads") {
                                    appState.selectedSidebarItem = .leads
                                }
                                .buttonStyle(.borderedProminent)
                            } else {
                                Button("Clear Filters") {
                                    appState.prospectsStatusFilter = nil
                                    appState.prospectsSearchText = ""
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Table(filteredProspects, selection: $bindableAppState.selectedProspectID, sortOrder: $sortOrder) {
                            TableColumn("Name", value: \.name) { prospect in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(prospect.name)
                                        .font(.body.weight(.medium))
                                    if !prospect.company.isEmpty {
                                        Text(prospect.company)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .width(min: 120, ideal: 155)

                            TableColumn("Nationality", value: \.nationality) { prospect in
                                Text(prospect.nationality.isEmpty ? "—" : prospect.nationality)
                                    .foregroundStyle(prospect.nationality.isEmpty ? .tertiary : .primary)
                                    .lineLimit(1)
                            }
                            .width(min: 85, ideal: 110)

                            TableColumn("Phone", value: \.phoneNumber) { prospect in
                                Text(prospect.phoneNumber)
                                    .monospacedDigit()
                            }
                            .width(min: 105, ideal: 125)

                            TableColumn("Email", value: \.email) { prospect in
                                Text(prospect.email.isEmpty ? "—" : prospect.email)
                                    .foregroundStyle(prospect.email.isEmpty ? .tertiary : .primary)
                                    .lineLimit(1)
                            }
                            .width(min: 120, ideal: 155)

                            TableColumn("Status", value: \.statusRaw) { prospect in
                                LeadStatusBadge(status: prospect.status)
                            }
                            .width(min: 110, ideal: 125)

                            TableColumn("No Answer") { prospect in
                                if prospect.noAnswerCount > 0 {
                                    StatusPill(
                                        text: "No Answer ×\(prospect.noAnswerCount)",
                                        color: .orange,
                                        icon: "phone.down"
                                    )
                                } else {
                                    Text("—")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .width(min: 105, ideal: 125)

                            TableColumn("Product / Service", value: \.productOrService) { prospect in
                                Text(prospect.productOrService.isEmpty ? "—" : prospect.productOrService)
                                    .foregroundStyle(prospect.productOrService.isEmpty ? .tertiary : .primary)
                                    .lineLimit(1)
                            }
                            .width(min: 105, ideal: 140)

                            TableColumn("Next Follow-up") { prospect in
                                if let nextFU = prospect.sortedFollowUps.first(where: { $0.status == .pending }) {
                                    Text(DubaiCalendar.formatDate(nextFU.dueDate))
                                        .font(.caption)
                                        .monospacedDigit()
                                        .foregroundStyle(nextFU.isOverdue() ? .red : .secondary)
                                } else {
                                    Text("—").foregroundStyle(.tertiary)
                                }
                            }
                            .width(min: 95, ideal: 110)

                            TableColumn("Last Connected") { prospect in
                                Text(prospect.lastContactedAt.map(DubaiCalendar.formatDateTime) ?? "—")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .width(min: 120, ideal: 140)

                            TableColumn("Actions") { prospect in
                                HStack(spacing: 5) {
                                    Button("Follow-up") {
                                        appState.activeSheet = .addFollowUp(prospect)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    switch appState.prospectsSectionTab {
                                    case .documentReceive:
                                        Button("Doc Received") {
                                            appState.activeSheet = .prospectAction(prospect, .documentReceived)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)

                                        Button("Overview") {
                                            appState.activeSheet = .prospectAction(prospect, .overviewSchedule)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)

                                    case .overviewSchedule:
                                        Button("Meeting") {
                                            appState.activeSheet = .prospectAction(prospect, .meetingSchedule)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)

                                    case .meetingSchedule:
                                        Button("Meeting Done") {
                                            appState.activeSheet = .prospectAction(prospect, .meetingDone)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)

                                        Button("Close Sale") {
                                            appState.activeSheet = .createSale(prospect, markAsWon: true)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)

                                    case .meetingDone:
                                        Button("Close Sale") {
                                            appState.activeSheet = .createSale(prospect, markAsWon: true)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                    }

                                    Button("No Answer") {
                                        appState.activeSheet = .markNoAnswer(prospect)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button("Lost") {
                                        appState.activeSheet = .markLost(prospect, initialReason: "Not Interested")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                            .width(min: 330, ideal: 390)
                        }
                        .contextMenu(forSelectionType: UUID.self) { selectedIDs in
                            if let id = selectedIDs.first, let prospect = prospects.first(where: { $0.id == id }) {
                                Button("Add Follow-up") {
                                    appState.activeSheet = .addFollowUp(prospect)
                                }
                                if prospect.prospectStage == .documentReceive {
                                    Button("Document Received") {
                                        appState.activeSheet = .prospectAction(prospect, .documentReceived)
                                    }
                                    Button("Overview Schedule") {
                                        appState.activeSheet = .prospectAction(prospect, .overviewSchedule)
                                    }
                                } else if prospect.prospectStage == .overviewSchedule {
                                    Button("Meeting Schedule") {
                                        appState.activeSheet = .prospectAction(prospect, .meetingSchedule)
                                    }
                                } else if prospect.prospectStage == .meetingSchedule {
                                    Button("Meeting Done") {
                                        appState.activeSheet = .prospectAction(prospect, .meetingDone)
                                    }
                                    Button("Close Sale (Move to Customers)") {
                                        appState.activeSheet = .createSale(prospect, markAsWon: true)
                                    }
                                } else if prospect.prospectStage == .meetingDone {
                                    Button("Close Sale (Move to Customers)") {
                                        appState.activeSheet = .createSale(prospect, markAsWon: true)
                                    }
                                }
                                Button("No Answer") {
                                    appState.activeSheet = .markNoAnswer(prospect)
                                }
                                Button("Lost") {
                                    appState.activeSheet = .markLost(prospect, initialReason: "Not Interested")
                                }
                            }
                        } primaryAction: { selectedIDs in
                            if let id = selectedIDs.first {
                                appState.selectedProspectID = id
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .searchable(text: $bindableAppState.prospectsSearchText, prompt: "Search prospect name, nationality, phone, or email")
            }
        }
        .navigationTitle("Prospects")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.activeSheet = .createSale(selectedProspect, markAsWon: true)
                } label: {
                    Label("Close Sale", systemImage: "checkmark.seal")
                }
            }
        }
    }
}
