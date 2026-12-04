import SwiftData
import SwiftUI

struct LogCallSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService

    @Query(sort: \Lead.name) private var leads: [Lead]

    let preselectedLead: Lead?

    @State private var selectedLeadID: UUID?
    @State private var callDate = Date()
    @State private var outcome: CallOutcome = .connected
    @State private var notes = ""
    @State private var newLeadStatus: LeadStatus = .contacted

    @State private var createFollowUp = false
    @State private var followUpDate = Date().addingTimeInterval(3600)
    @State private var followUpNotes = ""
    @State private var validationError: String?

    private var selectedLead: Lead? {
        if let preselectedLead { return preselectedLead }
        guard let selectedLeadID else { return nil }
        return leads.first { $0.id == selectedLeadID }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Log Call")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Select Lead *") {
                    if let preselectedLead {
                        LabeledContent("Lead") {
                            Text("\(preselectedLead.name) (\(preselectedLead.phoneNumber))")
                                .fontWeight(.medium)
                        }
                    } else {
                        SearchableLeadPicker(
                            leads: leads,
                            selectedLeadID: $selectedLeadID,
                            onSelect: { lead in
                                if lead.status != .won {
                                    if outcome == .notInterested || outcome == .wrongNumber {
                                        newLeadStatus = .lost
                                    } else if outcome == .noAnswer || outcome == .busy {
                                        newLeadStatus = lead.isProspect ? lead.status : .noAnswer
                                    } else if createFollowUp {
                                        newLeadStatus = .followUp
                                    } else if lead.status == .newUncalled || lead.status == .noAnswer {
                                        newLeadStatus = .contacted
                                    } else {
                                        newLeadStatus = lead.status
                                    }
                                } else {
                                    newLeadStatus = .won
                                }
                            }
                        )
                    }
                }

                Section("Call Details") {
                    DatePicker("Call Date & Time (\(DubaiCalendar.shortTimeZoneLabel))", selection: $callDate, displayedComponents: [.date, .hourAndMinute])
                        .environment(\.timeZone, DubaiCalendar.timeZone)

                    Picker("Outcome", selection: $outcome) {
                        ForEach(CallOutcome.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .onChange(of: outcome) { _, newOutcome in
                        if newOutcome == .callbackRequested {
                            createFollowUp = true
                        }
                        if let lead = selectedLead, lead.status != .won {
                            if newOutcome == .notInterested || newOutcome == .wrongNumber {
                                newLeadStatus = .lost
                            } else if newOutcome == .noAnswer || newOutcome == .busy {
                                newLeadStatus = lead.isProspect ? lead.status : .noAnswer
                            } else if createFollowUp {
                                newLeadStatus = .followUp
                            } else if lead.status == .newUncalled || lead.status == .noAnswer {
                                newLeadStatus = .contacted
                            }
                        }
                    }

                    Picker("Lead Status After Call", selection: $newLeadStatus) {
                        ForEach(LeadStatus.allCases) { st in
                            Text(st.rawValue).tag(st)
                        }
                    }

                    TextField("Call Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section("Follow-up") {
                    Toggle("Schedule a follow-up reminder", isOn: $createFollowUp)
                        .onChange(of: createFollowUp) { _, enabled in
                            if enabled && newLeadStatus != .won && newLeadStatus != .lost && outcome.isConnected {
                                newLeadStatus = .followUp
                            }
                        }

                    if createFollowUp {
                        DatePicker("Follow-up Due (\(DubaiCalendar.shortTimeZoneLabel))", selection: $followUpDate, displayedComponents: [.date, .hourAndMinute])
                            .environment(\.timeZone, DubaiCalendar.timeZone)
                        TextField("Follow-up Notes", text: $followUpNotes, axis: .vertical)
                            .lineLimit(2...4)
                    }
                }

                if let validationError {
                    Text(validationError)
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Save Call Log") {
                    saveCall()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 540, height: preselectedLead == nil ? 700 : 590)
        .onAppear {
            if let lead = preselectedLead {
                selectedLeadID = lead.id
                newLeadStatus = (lead.status == .newUncalled || lead.status == .noAnswer) ? .contacted : lead.status
            }
        }
    }

    private func saveCall() {
        guard let lead = selectedLead else {
            validationError = "Please select a lead for this call."
            return
        }
        validationError = nil

        let wasProspect = lead.isProspect
        let wasClient = lead.isClient

        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedNotes: String = {
            if !trimmedNotes.isEmpty { return trimmedNotes }
            if outcome == .noAnswer || outcome == .busy {
                return "Attempt #\(lead.noAnswerCount + 1) — \(outcome.rawValue)"
            }
            return ""
        }()

        let call = CallLog(
            lead: lead,
            callDate: callDate,
            outcome: outcome,
            notes: resolvedNotes
        )
        modelContext.insert(call)
        lead.callLogs.append(call)

        if let existingLast = lead.lastContactedAt {
            if callDate > existingLast {
                lead.lastContactedAt = callDate
            }
        } else {
            lead.lastContactedAt = callDate
        }

        lead.status = newLeadStatus
        if newLeadStatus == .lost {
            lead.lostReason = trimmedNotes.isEmpty ? outcome.rawValue : "\(outcome.rawValue): \(trimmedNotes)"
            lead.lostAt = callDate
        }

        var createdFollowUp: FollowUp?
        if createFollowUp {
            let fuNotes = followUpNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            let fu = FollowUp(
                lead: lead,
                dueDate: followUpDate,
                notes: fuNotes.isEmpty ? "Follow-up after \(outcome.rawValue) call" : fuNotes
            )
            modelContext.insert(fu)
            lead.followUps.append(fu)
            createdFollowUp = fu
        }

        try? modelContext.save()

        if let fu = createdFollowUp {
            Task {
                await notificationService.scheduleFollowUpNotification(fu, settings: settings)
            }
        }

        if newLeadStatus == .lost {
            if appState.selectedLeadID == lead.id { appState.selectedLeadID = nil }
            if appState.selectedProspectID == lead.id { appState.selectedProspectID = nil }
            appState.showToast("\(lead.name) moved to Reports → Lost (\(outcome.rawValue)).")
        } else if !wasProspect && !wasClient && lead.isProspect {
            if appState.selectedLeadID == lead.id {
                appState.selectedLeadID = nil
            }
            appState.selectedProspectID = lead.id
            appState.showToast("\(lead.name) connected and moved to Prospects.")
        } else if outcome == .noAnswer || outcome == .busy {
            appState.showToast("Marked \(outcome.rawValue) (#\(lead.noAnswerCount)) for \(lead.name).")
        } else {
            appState.showToast("Call logged for \(lead.name).")
        }
        dismiss()
    }
}

struct MarkNoAnswerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    let lead: Lead

    @State private var note = ""
    @State private var callDate = Date()

    private var nextAttemptNumber: Int {
        lead.noAnswerCount + 1
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("No Answer — Attempt #\(nextAttemptNumber)")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Lead") {
                    LabeledContent("Name") {
                        Text(lead.name).fontWeight(.medium)
                    }
                    LabeledContent("Phone") {
                        Text(lead.phoneNumber).monospacedDigit()
                    }
                    DatePicker("Attempt Time", selection: $callDate, displayedComponents: [.date, .hourAndMinute])
                        .environment(\.timeZone, DubaiCalendar.timeZone)
                }

                Section("Note") {
                    TextField("Enter note (optional)", text: $note, axis: .vertical)
                        .lineLimit(3...5)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Save No Answer (#\(nextAttemptNumber))") {
                    saveNoAnswer()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 440, height: 390)
    }

    private func saveNoAnswer() {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let callNotes = trimmed.isEmpty ? "Attempt #\(nextAttemptNumber) — No Answer" : trimmed
        let call = CallLog(
            lead: lead,
            callDate: callDate,
            outcome: .noAnswer,
            notes: callNotes
        )
        modelContext.insert(call)
        lead.callLogs.append(call)
        if let existingLast = lead.lastContactedAt {
            if callDate > existingLast {
                lead.lastContactedAt = callDate
            }
        } else {
            lead.lastContactedAt = callDate
        }
        if !lead.isProspect && !lead.isClient {
            lead.status = .noAnswer
        }
        try? modelContext.save()
        appState.showToast("No Answer #\(nextAttemptNumber) marked for \(lead.name) at \(DubaiCalendar.formatTime(callDate)).")
        dismiss()
    }
}

struct MarkLostSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    let lead: Lead
    let initialReason: String

    @State private var selectedReason = "Wrong Number"
    @State private var note = ""

    private var reasons: [String] {
        if lead.isProspect || lead.isClient {
            if lead.documentReceived || lead.prospectStage != .documentReceive {
                return ["Not Interested", "Not Available"]
            }
            return ["Not Interested", "Document Not Available", "Not Available"]
        }
        return ["Wrong Number", "Not Interested", "Not Eligible"]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Mark as Lost / Wrong Number")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Lead") {
                    LabeledContent("Name") {
                        Text(lead.name).fontWeight(.medium)
                    }
                    LabeledContent("Phone") {
                        Text(lead.phoneNumber).monospacedDigit()
                    }
                }

                Section("Reason & Note") {
                    Picker("Reason", selection: $selectedReason) {
                        ForEach(reasons, id: \.self) { reason in
                            Text(reason).tag(reason)
                        }
                    }

                    TextField("Mention note / details (optional)", text: $note, axis: .vertical)
                        .lineLimit(3...5)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Move to Lost") {
                    saveLost()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 440, height: 390)
        .onAppear {
            if reasons.contains(initialReason) {
                selectedReason = initialReason
            } else {
                selectedReason = reasons.first ?? "Not Interested"
            }
        }
    }

    private func saveLost() {
        let now = Date()
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let fullReason = trimmedNote.isEmpty ? selectedReason : "\(selectedReason): \(trimmedNote)"

        lead.status = .lost
        lead.lostReason = fullReason
        lead.lostAt = now

        if selectedReason == "Wrong Number" || selectedReason == "Not Interested" {
            let call = CallLog(
                lead: lead,
                callDate: now,
                outcome: selectedReason == "Wrong Number" ? .wrongNumber : .notInterested,
                notes: fullReason
            )
            modelContext.insert(call)
            lead.callLogs.append(call)
            lead.lastContactedAt = now
        }

        if appState.selectedLeadID == lead.id { appState.selectedLeadID = nil }
        if appState.selectedProspectID == lead.id { appState.selectedProspectID = nil }
        try? modelContext.save()
        appState.showToast("\(lead.name) moved to Reports → Lost (\(selectedReason)).")
        dismiss()
    }
}

struct MoveToProspectSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService

    let lead: Lead

    @State private var notes = ""
    @State private var scheduleNextFollowUp = true
    @State private var nextFollowUpDate: Date = Date().addingTimeInterval(24 * 3600)
    @State private var followUpNotes = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Move to Prospects")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Lead") {
                    LabeledContent("Name") {
                        Text(lead.name).fontWeight(.medium)
                    }
                    LabeledContent("Phone") {
                        Text(lead.phoneNumber).monospacedDigit()
                    }
                }

                Section("Notes") {
                    TextField("Conversation / prospect notes (optional)", text: $notes, axis: .vertical)
                        .lineLimit(3...5)
                }

                Section("Next Follow-up") {
                    Toggle("Schedule Next Follow-up", isOn: $scheduleNextFollowUp)

                    if scheduleNextFollowUp {
                        DatePicker(
                            "Date & Time",
                            selection: $nextFollowUpDate,
                            displayedComponents: [.date, .hourAndMinute]
                        )

                        TextField("Follow-up note (optional)", text: $followUpNotes)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Move to Prospects") {
                    saveProspect()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 460, height: 470)
    }

    private func saveProspect() {
        let now = Date()
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let callNotes = trimmedNotes.isEmpty ? "Moved to Prospects" : trimmedNotes

        let call = CallLog(
            lead: lead,
            callDate: now,
            outcome: .connected,
            notes: callNotes
        )
        modelContext.insert(call)
        lead.callLogs.append(call)

        lead.lastContactedAt = now
        if lead.status == .newUncalled || lead.status == .noAnswer || lead.status == .lost {
            lead.status = .contacted
        }
        lead.prospectStage = .documentReceive
        lead.documentReceived = false

        for existingFU in lead.followUps where existingFU.status == .pending {
            existingFU.status = .completed
            existingFU.completedAt = now
            notificationService.cancelFollowUpNotification(identifier: existingFU.notificationIdentifier)
        }

        if scheduleNextFollowUp {
            let trimmedFUNote = followUpNotes.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalFUNote = trimmedFUNote.isEmpty ? callNotes : trimmedFUNote
            let fu = FollowUp(
                lead: lead,
                dueDate: nextFollowUpDate,
                notes: finalFUNote
            )
            modelContext.insert(fu)
            lead.followUps.append(fu)
            Task {
                await notificationService.scheduleFollowUpNotification(fu, settings: settings)
            }
        }

        if appState.selectedLeadID == lead.id {
            appState.selectedLeadID = nil
        }
        try? modelContext.save()
        appState.openProspect(lead)
        appState.showToast("\(lead.name) moved to Prospects.")
        dismiss()
    }
}

struct ProspectActionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService

    let lead: Lead
    let kind: ProspectActionKind

    @State private var scheduledDate: Date = Date().addingTimeInterval(3600)
    @State private var meetingMode = "In-Person"
    @State private var notes = ""

    private let modes = ["In-Person", "Online / Video Call", "Phone Meeting"]

    private var scheduleSectionTitle: String {
        switch kind {
        case .documentReceived, .meetingDone:
            return "Next Follow-up"
        case .overviewSchedule:
            return "Overview Schedule"
        case .meetingSchedule:
            return "Meeting Schedule"
        }
    }

    private var scheduleDateLabel: String {
        switch kind {
        case .documentReceived, .meetingDone:
            return "Follow-up Date & Time"
        case .overviewSchedule, .meetingSchedule:
            return "Date & Time"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(kind.rawValue)
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Prospect") {
                    LabeledContent("Name") {
                        Text(lead.name).fontWeight(.medium)
                    }
                    LabeledContent("Phone") {
                        Text(lead.phoneNumber).monospacedDigit()
                    }
                }

                Section(scheduleSectionTitle) {
                    DatePicker(
                        scheduleDateLabel,
                        selection: $scheduledDate,
                        displayedComponents: [.date, .hourAndMinute]
                    )

                    if kind == .meetingSchedule {
                        Picker("Meeting Type", selection: $meetingMode) {
                            ForEach(modes, id: \.self) { mode in
                                Text(mode).tag(mode)
                            }
                        }
                    }
                }

                Section("Notes") {
                    TextField("Enter notes...", text: $notes, axis: .vertical)
                        .lineLimit(3...5)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Save") {
                    saveAction()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 450, height: 450)
    }

    private func saveAction() {
        let now = Date()
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)

        for existingFU in lead.followUps where existingFU.status == .pending {
            existingFU.status = .completed
            existingFU.completedAt = now
            notificationService.cancelFollowUpNotification(identifier: existingFU.notificationIdentifier)
        }

        switch kind {
        case .documentReceived:
            lead.documentReceived = true
            let noteText = trimmed.isEmpty ? "Document Received" : "Document Received: \(trimmed)"
            let fu = FollowUp(lead: lead, dueDate: scheduledDate, notes: noteText)
            modelContext.insert(fu)
            lead.followUps.append(fu)
            let call = CallLog(lead: lead, callDate: now, outcome: .connected, notes: noteText)
            modelContext.insert(call)
            lead.callLogs.append(call)
            lead.lastContactedAt = now
            Task { await notificationService.scheduleFollowUpNotification(fu, settings: settings) }

        case .overviewSchedule:
            lead.prospectStage = .overviewSchedule
            let noteText = trimmed.isEmpty ? "Overview Schedule" : "Overview Schedule: \(trimmed)"
            let fu = FollowUp(lead: lead, dueDate: scheduledDate, notes: noteText)
            modelContext.insert(fu)
            lead.followUps.append(fu)
            let call = CallLog(lead: lead, callDate: now, outcome: .connected, notes: noteText)
            modelContext.insert(call)
            lead.callLogs.append(call)
            lead.lastContactedAt = now
            Task { await notificationService.scheduleFollowUpNotification(fu, settings: settings) }

        case .meetingSchedule:
            lead.prospectStage = .meetingSchedule
            let meetingText = trimmed.isEmpty
                ? "[Meeting] \(meetingMode)"
                : "[Meeting] \(meetingMode) — \(trimmed)"
            let fu = FollowUp(lead: lead, dueDate: scheduledDate, notes: meetingText)
            modelContext.insert(fu)
            lead.followUps.append(fu)
            let callNote = trimmed.isEmpty
                ? "Meeting Scheduled (\(meetingMode))"
                : "Meeting Scheduled (\(meetingMode)): \(trimmed)"
            let call = CallLog(lead: lead, callDate: now, outcome: .connected, notes: callNote)
            modelContext.insert(call)
            lead.callLogs.append(call)
            lead.lastContactedAt = now
            Task { await notificationService.scheduleFollowUpNotification(fu, settings: settings) }

        case .meetingDone:
            lead.prospectStage = .meetingDone
            if let pendingMeeting = lead.sortedFollowUps.first(where: { $0.status == .pending && $0.notes.hasPrefix("[Meeting]") }) {
                pendingMeeting.status = .completed
                pendingMeeting.completedAt = now
                notificationService.cancelFollowUpNotification(identifier: pendingMeeting.notificationIdentifier)
            }
            let noteText = trimmed.isEmpty ? "Meeting Done" : "Meeting Done: \(trimmed)"
            let fu = FollowUp(lead: lead, dueDate: scheduledDate, notes: noteText)
            modelContext.insert(fu)
            lead.followUps.append(fu)
            let call = CallLog(lead: lead, callDate: now, outcome: .connected, notes: noteText)
            modelContext.insert(call)
            lead.callLogs.append(call)
            lead.lastContactedAt = now
            Task { await notificationService.scheduleFollowUpNotification(fu, settings: settings) }
        }

        appState.prospectsSectionTab = lead.prospectStage
        try? modelContext.save()
        appState.showToast("\(kind.rawValue) saved for \(lead.name).")
        dismiss()
    }
}
