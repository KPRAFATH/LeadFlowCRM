import SwiftData
import SwiftUI

struct LeadsListView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(NotificationService.self) private var notificationService

    @Query(sort: \Lead.createdAt, order: .reverse) private var leads: [Lead]

    @State private var customStartDate: Date = DubaiCalendar.startOfDay(for: Date())
    @State private var customEndDate: Date = DubaiCalendar.endOfDay(for: Date())
    @State private var sortOrder: [KeyPathComparator<Lead>] = [
        KeyPathComparator(\Lead.createdAt, order: .reverse)
    ]

    private var leadsPool: [Lead] {
        leads.filter(\.isInLeadsPool)
    }

    private var newLeadsCount: Int {
        leadsPool.filter(\.isNewLead).count
    }

    private var scheduledCount: Int {
        leadsPool.filter(\.isScheduledNextTime).count
    }

    private var noAnswerLeadsCount: Int {
        leadsPool.filter(\.isNoAnswerLead).count
    }

    private var availableSources: [String] {
        let sources = Set(leadsPool.map(\.leadSource).filter { !$0.isEmpty })
        return ["All"] + sources.sorted()
    }

    private var filteredLeads: [Lead] {
        let trimmedQuery = appState.leadsSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let dateRange: (start: Date, end: Date)? = {
            if appState.leadsDatePreset == .custom {
                return (
                    DubaiCalendar.startOfDay(for: min(customStartDate, customEndDate)),
                    DubaiCalendar.endOfDay(for: max(customStartDate, customEndDate))
                )
            }
            return DubaiCalendar.range(for: appState.leadsDatePreset)
        }()

        let filtered = leadsPool.filter { lead in
            switch appState.leadsSectionTab {
            case .newLeads:
                if !lead.isNewLead { return false }
            case .scheduleNextTime:
                if !lead.isScheduledNextTime { return false }
            case .noAnswer:
                if !lead.isNoAnswerLead { return false }
            }

            if appState.leadsSourceFilter != "All" && lead.leadSource != appState.leadsSourceFilter {
                return false
            }
            if let dateRange {
                if lead.createdAt < dateRange.start || lead.createdAt > dateRange.end {
                    return false
                }
            }
            if !trimmedQuery.isEmpty && !SearchableLeadPicker.matches(lead, query: trimmedQuery) {
                return false
            }
            return true
        }

        return filtered.sorted(using: sortOrder)
    }

    private var selectedLead: Lead? {
        guard let id = appState.selectedLeadID else { return nil }
        return leadsPool.first { $0.id == id }
    }

    var body: some View {
        @Bindable var bindableAppState = appState

        Group {
            if let lead = selectedLead {
                LeadDetailView(lead: lead) {
                    appState.selectedLeadID = nil
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    HStack {
                        Picker("", selection: $bindableAppState.leadsSectionTab) {
                            ForEach(LeadsSectionTab.allCases) { tab in
                                Text(sectionTitle(tab)).tag(tab)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 460)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
                    .background(.bar)

                    filterBar
                    Divider()

                    if filteredLeads.isEmpty {
                        ContentUnavailableView {
                            Label(
                                leads.isEmpty ? "No Leads Yet" : "No Leads in \(appState.leadsSectionTab.rawValue)",
                                systemImage: emptyStateIcon
                            )
                        } description: {
                            Text(emptyStateDescription)
                        } actions: {
                            if leads.isEmpty {
                                Button("Add Lead") { appState.activeSheet = .addLead }
                                    .buttonStyle(.borderedProminent)
                                Button("Import Excel / CSV") { appState.activeSheet = .importLeads }
                            } else if appState.leadsSourceFilter != "All" || appState.leadsDatePreset != .allTime || !appState.leadsSearchText.isEmpty {
                                Button("Clear Filters") { clearFilters() }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Table(filteredLeads, selection: $bindableAppState.selectedLeadID, sortOrder: $sortOrder) {
                            TableColumn("Name", value: \.name) { lead in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(lead.name)
                                        .font(.body.weight(.medium))
                                    if !lead.company.isEmpty {
                                        Text(lead.company)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .width(min: 120, ideal: 155)

                            TableColumn("Nationality", value: \.nationality) { lead in
                                Text(lead.nationality.isEmpty ? "—" : lead.nationality)
                                    .foregroundStyle(lead.nationality.isEmpty ? .tertiary : .primary)
                                    .lineLimit(1)
                            }
                            .width(min: 85, ideal: 110)

                            TableColumn("Phone", value: \.phoneNumber) { lead in
                                Text(lead.phoneNumber)
                                    .monospacedDigit()
                            }
                            .width(min: 105, ideal: 125)

                            TableColumn("Email", value: \.email) { lead in
                                Text(lead.email.isEmpty ? "—" : lead.email)
                                    .foregroundStyle(lead.email.isEmpty ? .tertiary : .primary)
                                    .lineLimit(1)
                            }
                            .width(min: 120, ideal: 160)

                            TableColumn("Age Category", value: \.ageCategory) { lead in
                                Text(lead.ageCategory.isEmpty ? "—" : lead.ageCategory)
                                    .foregroundStyle(lead.ageCategory.isEmpty ? .tertiary : .primary)
                                    .lineLimit(1)
                            }
                            .width(min: 85, ideal: 100)

                            TableColumn(appState.leadsSectionTab == .scheduleNextTime ? "Next Schedule" : "No Answer") { lead in
                                if appState.leadsSectionTab == .scheduleNextTime {
                                    if let nextFU = lead.sortedFollowUps.first(where: { $0.status == .pending }) {
                                        Text(DubaiCalendar.formatDateTime(nextFU.dueDate))
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(nextFU.isOverdue() ? .red : .orange)
                                    } else {
                                        Text("—").foregroundStyle(.tertiary)
                                    }
                                } else if lead.noAnswerCount > 0 {
                                    StatusPill(
                                        text: "No Answer ×\(lead.noAnswerCount)",
                                        color: .orange,
                                        icon: "phone.down"
                                    )
                                } else {
                                    Text("—")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .width(min: 110, ideal: 135)

                            TableColumn("Last Attempt") { lead in
                                Text(lead.lastNoAnswerAt.map(DubaiCalendar.formatDateTime) ?? (lead.lastContactedAt.map(DubaiCalendar.formatDateTime) ?? "Never"))
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(lead.lastNoAnswerAt == nil && lead.lastContactedAt == nil ? .tertiary : .secondary)
                            }
                            .width(min: 110, ideal: 135)

                            TableColumn("Actions") { lead in
                                HStack(spacing: 5) {
                                    Button("Prospect") {
                                        appState.activeSheet = .moveToProspect(lead)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)

                                    Button("Follow-up") {
                                        appState.activeSheet = .addFollowUp(lead)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button("No Answer") {
                                        appState.activeSheet = .markNoAnswer(lead)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button("Lost") {
                                        appState.activeSheet = .markLost(lead, initialReason: "Not Interested")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                            .width(min: 275, ideal: 300)
                        }
                        .contextMenu(forSelectionType: UUID.self) { selectedIDs in
                            if let id = selectedIDs.first, let lead = leads.first(where: { $0.id == id }) {
                                Button("Move to Prospects") {
                                    appState.activeSheet = .moveToProspect(lead)
                                }
                                Button("Add Follow-up") {
                                    appState.activeSheet = .addFollowUp(lead)
                                }
                                Button("Mark No Answer (#\(lead.noAnswerCount + 1))...") {
                                    appState.activeSheet = .markNoAnswer(lead)
                                }
                                Button("Lost...") {
                                    appState.activeSheet = .markLost(lead, initialReason: "Not Interested")
                                }
                                Divider()
                                Button("Edit Lead") {
                                    appState.activeSheet = .editLead(lead)
                                }
                            }
                        } primaryAction: { selectedIDs in
                            if let id = selectedIDs.first {
                                appState.selectedLeadID = id
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .searchable(text: $bindableAppState.leadsSearchText, prompt: "Search name, nationality, phone, or email")
            }
        }
        .navigationTitle("Leads")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    appState.activeSheet = .importLeads
                } label: {
                    Label("Import Excel / CSV", systemImage: "square.and.arrow.down")
                }

                Button {
                    appState.activeSheet = .addLead
                } label: {
                    Label("Add Lead", systemImage: "plus")
                }
            }
        }
    }

    private func sectionTitle(_ tab: LeadsSectionTab) -> String {
        switch tab {
        case .newLeads:
            return "New Leads"
        case .scheduleNextTime:
            return "Schedule Next Time"
        case .noAnswer:
            return "No Answer (\(noAnswerLeadsCount))"
        }
    }

    private var emptyStateIcon: String {
        switch appState.leadsSectionTab {
        case .newLeads: return "sparkles"
        case .scheduleNextTime: return "calendar.badge.clock"
        case .noAnswer: return "phone.down"
        }
    }

    private var emptyStateDescription: String {
        if leads.isEmpty {
            return "Add a lead manually or import an Excel (.xlsx) or CSV (.csv) spreadsheet."
        }
        switch appState.leadsSectionTab {
        case .newLeads:
            return "No uncalled new leads matching your filters."
        case .scheduleNextTime:
            return "Use Schedule on any lead to schedule a callback for next time."
        case .noAnswer:
            return "Leads marked No Answer appear here with their attempt counts and timestamps."
        }
    }

    private var filterBar: some View {
        @Bindable var bindableAppState = appState

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("Source", selection: $bindableAppState.leadsSourceFilter) {
                    ForEach(availableSources, id: \.self) { src in
                        Text(src == "All" ? "All Sources" : src).tag(src)
                    }
                }
                .frame(maxWidth: 180)

                Picker("Created", selection: $bindableAppState.leadsDatePreset) {
                    ForEach(DateRangePreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .frame(maxWidth: 170)

                Spacer()

                if appState.leadsSourceFilter != "All"
                    || appState.leadsDatePreset != .allTime
                    || !appState.leadsSearchText.isEmpty {
                    Button("Reset") {
                        clearFilters()
                    }
                    .buttonStyle(.borderless)
                }
            }

            if appState.leadsDatePreset == .custom {
                HStack(spacing: 12) {
                    DatePicker("From", selection: $customStartDate, displayedComponents: .date)
                        .labelsHidden()
                    Text("to")
                        .foregroundStyle(.secondary)
                    DatePicker("To", selection: $customEndDate, displayedComponents: .date)
                        .labelsHidden()
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func clearFilters() {
        appState.leadsSearchText = ""
        appState.leadsStatusFilter = nil
        appState.leadsSourceFilter = "All"
        appState.leadsDatePreset = .allTime
    }

    private func moveToProspects(_ lead: Lead) {
        let now = Date()
        if !lead.hasConnectedCall {
            let call = CallLog(
                lead: lead,
                callDate: now,
                outcome: .connected,
                notes: "Moved to Prospects"
            )
            modelContext.insert(call)
            lead.callLogs.append(call)
        }
        lead.lastContactedAt = now
        if lead.status == .newUncalled || lead.status == .noAnswer || lead.status == .lost {
            lead.status = .contacted
        }
        if appState.selectedLeadID == lead.id {
            appState.selectedLeadID = nil
        }
        try? modelContext.save()
        appState.openProspect(lead)
        appState.showToast("\(lead.name) moved to Prospects.")
    }
}
