import SwiftData
import SwiftUI

struct FollowUpsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService
    @Environment(AuthSession.self) private var authSession

    @Query(sort: \FollowUp.dueDate, order: .forward) private var followUps: [FollowUp]

    @State private var searchText = ""
    @State private var followUpToDelete: FollowUp?

    private var now: Date { Date() }

    private var nonMeetingFollowUps: [FollowUp] {
        followUps.filter { !$0.notes.hasPrefix("[Meeting]") && ($0.lead.map { authSession.currentUser?.canViewLead($0) ?? true } ?? (authSession.currentUser?.isAdmin ?? true)) }
    }

    private func matchesAudience(_ fu: FollowUp, audience: FollowUpAudienceTab) -> Bool {
        guard let lead = fu.lead else {
            return audience == .lead
        }
        switch audience {
        case .lead:
            return !lead.isProspect && !lead.isClient
        case .documentReceive:
            return lead.isProspect && lead.prospectStage == .documentReceive
        case .overviewSchedule:
            return lead.isProspect && lead.prospectStage == .overviewSchedule
        case .meetingSchedule:
            return lead.isProspect && lead.prospectStage == .meetingSchedule
        case .meetingDone:
            return lead.isProspect && lead.prospectStage == .meetingDone
        case .customer:
            return lead.isClient
        }
    }

    private var audienceFollowUps: [FollowUp] {
        nonMeetingFollowUps.filter { matchesAudience($0, audience: appState.followUpAudienceTab) }
    }

    private var filteredFollowUps: [FollowUp] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let normQuery = PhoneNumberNormalizer.normalize(query)

        return audienceFollowUps.filter { fu in
            let matchesTab: Bool
            switch appState.followUpFilterSelection {
            case .overdue:
                matchesTab = fu.isOverdue(reference: now)
            case .today:
                matchesTab = fu.isDueToday(reference: now)
            case .upcoming:
                matchesTab = fu.isUpcoming(withinDays: settings.reminderWindowDays, reference: now)
            case .allPending:
                matchesTab = fu.status == .pending
            case .history:
                matchesTab = fu.status != .pending
            }
            guard matchesTab else { return false }

            if !query.isEmpty {
                let leadName = fu.lead?.name ?? ""
                let leadPhone = fu.lead?.phoneNumber ?? ""
                let leadNorm = fu.lead?.normalizedPhone ?? ""
                return leadName.localizedCaseInsensitiveContains(query)
                    || leadPhone.localizedCaseInsensitiveContains(query)
                    || (!normQuery.isEmpty && leadNorm.contains(normQuery))
                    || fu.notes.localizedCaseInsensitiveContains(query)
            }
            return true
        }
    }

    var body: some View {
        @Bindable var bindableAppState = appState

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker("Audience", selection: $bindableAppState.followUpAudienceTab) {
                    ForEach(FollowUpAudienceTab.allCases) { tab in
                        let count = nonMeetingFollowUps.filter {
                            matchesAudience($0, audience: tab) && $0.status == .pending
                        }.count
                        Text("\(tab.rawValue) (\(count))").tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 4)
            .background(.bar)

            HStack {
                Picker("Filter", selection: $bindableAppState.followUpFilterSelection) {
                    ForEach(FollowUpFilterTab.allCases) { tab in
                        Text(tabTitle(tab)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 680)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            if filteredFollowUps.isEmpty {
                ContentUnavailableView {
                    Label("No Follow-ups in \"\(appState.followUpFilterSelection.rawValue)\"", systemImage: "calendar.badge.checkmark")
                } description: {
                    Text("Create a follow-up reminder to keep track of callbacks and meetings.")
                } actions: {
                    Button("Add Follow-up") {
                        appState.activeSheet = .addFollowUp(nil)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(filteredFollowUps, selection: $bindableAppState.selectedFollowUpID) {
                    TableColumn("Due Date & Time (\(DubaiCalendar.shortTimeZoneLabel))") { fu in
                        Text(DubaiCalendar.formatDateTime(fu.dueDate))
                            .monospacedDigit()
                            .foregroundStyle(fu.isOverdue(reference: now) ? .red : .primary)
                    }
                    .width(min: 155, ideal: 175)

                    TableColumn("Lead / Customer") { fu in
                        if let lead = fu.lead {
                            HStack(spacing: 6) {
                                Button(lead.name) {
                                    appState.openLead(lead)
                                }
                                .buttonStyle(.link)
                                .lineLimit(1)
                                if lead.isClient {
                                    StatusPill(text: "Customer", color: .green)
                                } else if lead.isProspect {
                                    StatusPill(text: "Prospect", color: .teal)
                                }
                            }
                        } else {
                            Text("Unknown Lead").foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 150, ideal: 195)

                    TableColumn("Phone") { fu in
                        Text(fu.lead?.phoneNumber ?? "—")
                            .monospacedDigit()
                    }
                    .width(min: 110, ideal: 130)

                    TableColumn("Status") { fu in
                        FollowUpStatusBadge(status: fu.status, isOverdue: fu.isOverdue(reference: now))
                    }
                    .width(min: 110, ideal: 125)

                    TableColumn("Notes") { fu in
                        Text(fu.notes.isEmpty ? "—" : fu.notes)
                            .foregroundStyle(fu.notes.isEmpty ? .tertiary : .primary)
                            .lineLimit(2)
                    }

                    TableColumn("Actions") { fu in
                        HStack(spacing: 6) {
                            if fu.status == .pending {
                                if let lead = fu.lead {
                                    Button(nextStepTitle(for: lead)) {
                                        triggerNextStep(for: lead)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }

                                Button("Reschedule") {
                                    appState.activeSheet = .editFollowUp(fu)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Cancel") {
                                    cancelFollowUp(fu)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Button(role: .destructive) {
                                followUpToDelete = fu
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .width(min: 230, ideal: 250)
                }
            }
        }
        .navigationTitle("Follow-ups")
        .searchable(text: $searchText, prompt: "Search lead, customer, phone, or notes")
        .onChange(of: appState.selectedFollowUpID) { _, newValue in
            guard let id = newValue else { return }
            if let lead = followUps.first(where: { $0.id == id })?.lead {
                appState.openLead(lead)
            }
            appState.selectedFollowUpID = nil
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.activeSheet = .addFollowUp(nil)
                } label: {
                    Label("Add Follow-up", systemImage: "calendar.badge.plus")
                }
            }
        }
        .confirmationDialog(
            "Delete Follow-up?",
            isPresented: Binding(
                get: { followUpToDelete != nil },
                set: { if !$0 { followUpToDelete = nil } }
            ),
            presenting: followUpToDelete
        ) { fu in
            Button("Delete Follow-up", role: .destructive) {
                notificationService.cancelFollowUpNotification(identifier: fu.notificationIdentifier)
                modelContext.delete(fu)
                try? modelContext.save()
                appState.showToast("Follow-up deleted.")
                followUpToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                followUpToDelete = nil
            }
        } message: { _ in
            Text("This follow-up reminder will be permanently deleted.")
        }
    }

    private func tabTitle(_ tab: FollowUpFilterTab) -> String {
        switch tab {
        case .overdue:
            let count = audienceFollowUps.filter { $0.isOverdue(reference: now) }.count
            return "Overdue (\(count))"
        case .today:
            let count = audienceFollowUps.filter { $0.isDueToday(reference: now) }.count
            return "Today (\(count))"
        case .upcoming:
            let count = audienceFollowUps.filter { $0.isUpcoming(withinDays: settings.reminderWindowDays, reference: now) }.count
            return "Next \(settings.reminderWindowDays)d (\(count))"
        case .allPending:
            let count = audienceFollowUps.filter { $0.status == .pending }.count
            return "All Pending (\(count))"
        case .history:
            return "History"
        }
    }

    private func nextStepTitle(for lead: Lead) -> String {
        if lead.isClient { return "Add Sale" }
        if !lead.isProspect { return "Prospect" }
        switch lead.prospectStage {
        case .documentReceive:
            return lead.documentReceived ? "Overview" : "Doc Received"
        case .overviewSchedule:
            return "Meeting"
        case .meetingSchedule:
            return "Meeting Done"
        case .meetingDone:
            return "Close Sale"
        }
    }

    private func triggerNextStep(for lead: Lead) {
        if lead.isClient {
            appState.activeSheet = .createSale(lead, markAsWon: true)
            return
        }
        if !lead.isProspect {
            appState.activeSheet = .moveToProspect(lead)
            return
        }
        switch lead.prospectStage {
        case .documentReceive:
            appState.activeSheet = .prospectAction(lead, lead.documentReceived ? .overviewSchedule : .documentReceived)
        case .overviewSchedule:
            appState.activeSheet = .prospectAction(lead, .meetingSchedule)
        case .meetingSchedule:
            appState.activeSheet = .prospectAction(lead, .meetingDone)
        case .meetingDone:
            appState.activeSheet = .createSale(lead, markAsWon: true)
        }
    }

    private func completeFollowUp(_ fu: FollowUp) {
        fu.status = .completed
        fu.completedAt = Date()
        try? modelContext.save()
        notificationService.cancelFollowUpNotification(identifier: fu.notificationIdentifier)
        appState.showToast("Follow-up marked completed.")
    }

    private func cancelFollowUp(_ fu: FollowUp) {
        fu.status = .cancelled
        try? modelContext.save()
        notificationService.cancelFollowUpNotification(identifier: fu.notificationIdentifier)
        appState.showToast("Follow-up cancelled.")
    }
}

// MARK: - Schedule & Follow-ups Hub

struct ScheduleAndFollowUpsHubView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var bindableAppState = appState

        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $bindableAppState.scheduleHubTab) {
                    ForEach(ScheduleHubTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 340)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            if appState.scheduleHubTab == .meetings {
                ScheduleMeetingView()
            } else {
                FollowUpsView()
            }
        }
        .navigationTitle(appState.scheduleHubTab.rawValue)
    }
}

// MARK: - Schedule Meeting View

struct ScheduleMeetingView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(NotificationService.self) private var notificationService
    @Environment(AuthSession.self) private var authSession

    @Query(sort: \FollowUp.dueDate, order: .forward) private var followUps: [FollowUp]

    @State private var selectedTab: MeetingTab = .upcoming
    @State private var selectedMeetingID: UUID?
    @State private var searchText = ""
    @State private var showNewMeetingSheet = false

    enum MeetingTab: String, CaseIterable, Identifiable {
        case upcoming = "Upcoming"
        case today = "Today"
        case overdue = "Overdue"
        case history = "Completed / Cancelled"

        var id: String { rawValue }
    }

    private var meetings: [FollowUp] {
        followUps.filter { $0.notes.hasPrefix("[Meeting]") && ($0.lead.map { authSession.currentUser?.canViewLead($0) ?? true } ?? (authSession.currentUser?.isAdmin ?? true)) }
    }

    private var now: Date { Date() }

    private var filteredMeetings: [FollowUp] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return meetings.filter { meeting in
            let matchesTab: Bool
            switch selectedTab {
            case .upcoming:
                matchesTab = meeting.status == .pending && meeting.dueDate >= now
            case .today:
                matchesTab = meeting.status == .pending && DubaiCalendar.isToday(meeting.dueDate, reference: now)
            case .overdue:
                matchesTab = meeting.isOverdue(reference: now)
            case .history:
                matchesTab = meeting.status != .pending
            }
            guard matchesTab else { return false }

            if !query.isEmpty {
                let leadMatches = meeting.lead.map { SearchableLeadPicker.matches($0, query: query) } ?? false
                return leadMatches || meeting.notes.localizedCaseInsensitiveContains(query)
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Filter", selection: $selectedTab) {
                    ForEach(MeetingTab.allCases) { tab in
                        Text(tabTitle(tab)).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 540)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.bar)

            Divider()

            if filteredMeetings.isEmpty {
                ContentUnavailableView {
                    Label("No Meetings in \"\(selectedTab.rawValue)\"", systemImage: "calendar.badge.plus")
                } description: {
                    Text("Schedule a meeting with a Lead, Prospect, or Customer.")
                } actions: {
                    Button("Schedule Meeting") {
                        showNewMeetingSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(filteredMeetings, selection: $selectedMeetingID) {
                    TableColumn("Meeting Date & Time") { meeting in
                        Text(DubaiCalendar.formatDateTime(meeting.dueDate))
                            .monospacedDigit()
                            .foregroundStyle(meeting.isOverdue(reference: now) ? .red : .primary)
                    }
                    .width(min: 145, ideal: 165)

                    TableColumn("Name") { meeting in
                        if let lead = meeting.lead {
                            Button(lead.name) {
                                appState.openLead(lead)
                            }
                            .buttonStyle(.link)
                            .lineLimit(1)
                        } else {
                            Text("—").foregroundStyle(.tertiary)
                        }
                    }
                    .width(min: 120, ideal: 155)

                    TableColumn("Nationality") { meeting in
                        let nat = meeting.lead?.nationality ?? ""
                        Text(nat.isEmpty ? "—" : nat)
                            .foregroundStyle(nat.isEmpty ? .tertiary : .primary)
                            .lineLimit(1)
                    }
                    .width(min: 85, ideal: 110)

                    TableColumn("Phone") { meeting in
                        Text(meeting.lead?.phoneNumber ?? "—")
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .width(min: 105, ideal: 125)

                    TableColumn("Email") { meeting in
                        let email = meeting.lead?.email ?? ""
                        Text(email.isEmpty ? "—" : email)
                            .foregroundStyle(email.isEmpty ? .tertiary : .primary)
                            .lineLimit(1)
                    }
                    .width(min: 120, ideal: 155)

                    TableColumn("Details") { meeting in
                        Text(cleanMeetingNotes(meeting.notes))
                            .lineLimit(2)
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 140, ideal: 210)

                    TableColumn("Status") { meeting in
                        StatusPill(text: meeting.status.rawValue, color: meeting.status.color)
                    }
                    .width(min: 90, ideal: 105)

                    TableColumn("Actions") { meeting in
                        if meeting.status == .pending {
                            HStack(spacing: 6) {
                                if let lead = meeting.lead {
                                    Button(meetingNextStepTitle(for: lead)) {
                                        triggerMeetingNextStep(for: lead)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                }

                                Button("Reschedule") {
                                    appState.activeSheet = .editFollowUp(meeting)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Cancel") {
                                    cancelMeeting(meeting)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        } else {
                            Text("—").foregroundStyle(.tertiary)
                        }
                    }
                    .width(min: 210, ideal: 240)
                }
            }
        }
        .navigationTitle("Schedule Meeting")
        .searchable(text: $searchText, prompt: "Search name, nationality, phone, email, or details")
        .onChange(of: selectedMeetingID) { _, newValue in
            guard let id = newValue else { return }
            if let lead = meetings.first(where: { $0.id == id })?.lead {
                appState.openLead(lead)
            }
            selectedMeetingID = nil
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showNewMeetingSheet = true
                } label: {
                    Label("Schedule Meeting", systemImage: "calendar.badge.plus")
                }
            }
        }
        .sheet(isPresented: $showNewMeetingSheet) {
            ScheduleMeetingFormSheet()
        }
    }

    private func tabTitle(_ tab: MeetingTab) -> String {
        switch tab {
        case .upcoming:
            let count = meetings.filter { $0.status == .pending && $0.dueDate >= now }.count
            return "Upcoming (\(count))"
        case .today:
            let count = meetings.filter { $0.status == .pending && DubaiCalendar.isToday($0.dueDate, reference: now) }.count
            return "Today (\(count))"
        case .overdue:
            let count = meetings.filter { $0.isOverdue(reference: now) }.count
            return "Overdue (\(count))"
        case .history:
            return "History"
        }
    }

    private func cleanMeetingNotes(_ notes: String) -> String {
        let stripped = notes.replacingOccurrences(of: "[Meeting]", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? "Scheduled Meeting" : stripped
    }

    private func meetingNextStepTitle(for lead: Lead) -> String {
        if lead.isClient { return "Add Sale" }
        if !lead.isProspect { return "Prospect" }
        switch lead.prospectStage {
        case .documentReceive:
            return lead.documentReceived ? "Overview" : "Doc Received"
        case .overviewSchedule:
            return "Meeting"
        case .meetingSchedule:
            return "Meeting Done"
        case .meetingDone:
            return "Close Sale"
        }
    }

    private func triggerMeetingNextStep(for lead: Lead) {
        if lead.isClient {
            appState.activeSheet = .createSale(lead, markAsWon: true)
            return
        }
        if !lead.isProspect {
            appState.activeSheet = .moveToProspect(lead)
            return
        }
        switch lead.prospectStage {
        case .documentReceive:
            appState.activeSheet = .prospectAction(lead, lead.documentReceived ? .overviewSchedule : .documentReceived)
        case .overviewSchedule:
            appState.activeSheet = .prospectAction(lead, .meetingSchedule)
        case .meetingSchedule:
            appState.activeSheet = .prospectAction(lead, .meetingDone)
        case .meetingDone:
            appState.activeSheet = .createSale(lead, markAsWon: true)
        }
    }

    private func completeMeeting(_ meeting: FollowUp) {
        meeting.status = .completed
        meeting.completedAt = Date()
        try? modelContext.save()
        notificationService.cancelFollowUpNotification(identifier: meeting.notificationIdentifier)
        appState.showToast("Meeting marked completed.")
    }

    private func cancelMeeting(_ meeting: FollowUp) {
        meeting.status = .cancelled
        try? modelContext.save()
        notificationService.cancelFollowUpNotification(identifier: meeting.notificationIdentifier)
        appState.showToast("Meeting cancelled.")
    }
}

struct ScheduleMeetingFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService
    @Environment(AuthSession.self) private var authSession

    @Query(sort: \Lead.name) private var allLeads: [Lead]

    @State private var selectedLeadID: UUID?
    @State private var meetingDate: Date = Date().addingTimeInterval(3600)
    @State private var meetingMode = "In-Person"
    @State private var notes = ""

    private let modes = ["In-Person", "Online / Video Call", "Phone Meeting"]

    private var selectedLead: Lead? {
        guard let selectedLeadID else { return nil }
        return allLeads.first { $0.id == selectedLeadID }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Schedule Meeting")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Person") {
                    SearchableLeadPicker(
                        leads: allLeads.filter { $0.status != .lost },
                        selectedLeadID: $selectedLeadID
                    )
                }

                Section("Meeting Details") {
                    DatePicker(
                        "Date & Time",
                        selection: $meetingDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )

                    Picker("Meeting Type", selection: $meetingMode) {
                        ForEach(modes, id: \.self) { mode in
                            Text(mode).tag(mode)
                        }
                    }

                    TextField("Agenda / Location / Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...5)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Schedule Meeting") {
                    saveMeeting()
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedLead == nil)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 480, height: 440)
    }

    private func saveMeeting() {
        guard let lead = selectedLead else { return }
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let fullNote = trimmed.isEmpty ? "[Meeting] \(meetingMode)" : "[Meeting] \(meetingMode) — \(trimmed)"

        let fu = FollowUp(
            lead: lead,
            dueDate: meetingDate,
            notes: fullNote
        )
        modelContext.insert(fu)
        lead.followUps.append(fu)
        try? modelContext.save()

        Task {
            await notificationService.scheduleFollowUpNotification(fu, settings: settings)
        }
        appState.showToast("Meeting scheduled with \(lead.name).")
        dismiss()
    }
}
