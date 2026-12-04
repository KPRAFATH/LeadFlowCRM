import SwiftData
import SwiftUI

struct FollowUpFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService

    @Query(sort: \Lead.name) private var leads: [Lead]

    let preselectedLead: Lead?
    let existingFollowUp: FollowUp?

    @State private var selectedLeadID: UUID?
    @State private var dueDate = Date().addingTimeInterval(3600)
    @State private var notes = ""
    @State private var status: FollowUpStatus = .pending
    @State private var validationError: String?

    private var selectedLead: Lead? {
        if let preselectedLead { return preselectedLead }
        if let existingLead = existingFollowUp?.lead { return existingLead }
        guard let selectedLeadID else { return nil }
        return leads.first { $0.id == selectedLeadID }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(existingFollowUp == nil ? "Schedule Follow-up" : "Reschedule / Edit Follow-up")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            Form {
                Section("Select Lead *") {
                    if let lead = preselectedLead ?? existingFollowUp?.lead {
                        LabeledContent("Lead") {
                            Text("\(lead.name) (\(lead.phoneNumber))")
                                .fontWeight(.medium)
                        }
                    } else {
                        SearchableLeadPicker(
                            leads: leads,
                            selectedLeadID: $selectedLeadID
                        )
                    }
                }

                Section("Reminder Schedule") {
                    DatePicker("Due Date & Time (\(DubaiCalendar.shortTimeZoneLabel))", selection: $dueDate, displayedComponents: [.date, .hourAndMinute])
                        .environment(\.timeZone, DubaiCalendar.timeZone)

                    if existingFollowUp != nil {
                        Picker("Status", selection: $status) {
                            ForEach(FollowUpStatus.allCases) { st in
                                Text(st.rawValue).tag(st)
                            }
                        }
                    }

                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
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
                Button(existingFollowUp == nil ? "Create Follow-up" : "Save Follow-up") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 520, height: (preselectedLead == nil && existingFollowUp == nil) ? 580 : 440)
        .onAppear {
            if let existing = existingFollowUp {
                selectedLeadID = existing.lead?.id
                dueDate = existing.dueDate
                notes = existing.notes
                status = existing.status
            } else if let lead = preselectedLead {
                selectedLeadID = lead.id
            }
        }
    }

    private func save() {
        guard let lead = selectedLead else {
            validationError = "Please select a lead."
            return
        }
        validationError = nil

        if let existing = existingFollowUp {
            existing.dueDate = dueDate
            existing.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.status = status
            if status == .completed && existing.completedAt == nil {
                existing.completedAt = Date()
            } else if status == .pending {
                existing.completedAt = nil
            }
            try? modelContext.save()

            Task {
                if existing.status == .pending {
                    await notificationService.scheduleFollowUpNotification(existing, settings: settings)
                } else {
                    notificationService.cancelFollowUpNotification(identifier: existing.notificationIdentifier)
                }
            }
            appState.showToast("Follow-up updated.")
        } else {
            let fu = FollowUp(
                lead: lead,
                dueDate: dueDate,
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            modelContext.insert(fu)
            lead.followUps.append(fu)
            if lead.status == .contacted {
                lead.status = .followUp
            }
            try? modelContext.save()

            Task {
                await notificationService.scheduleFollowUpNotification(fu, settings: settings)
            }
            if lead.isInLeadsPool {
                appState.showToast("Scheduled next time for \(lead.name).")
            } else {
                appState.showToast("Follow-up scheduled for \(lead.name).")
            }
        }
        dismiss()
    }
}
