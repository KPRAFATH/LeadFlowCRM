import SwiftData
import SwiftUI

struct CallsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState

    @Query(sort: \CallLog.callDate, order: .reverse) private var callLogs: [CallLog]

    @State private var customStartDate: Date = DubaiCalendar.startOfDay(for: Date())
    @State private var customEndDate: Date = DubaiCalendar.endOfDay(for: Date())
    @State private var callToDelete: CallLog?

    private var filteredCalls: [CallLog] {
        let query = appState.callsSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let normQuery = PhoneNumberNormalizer.normalize(query)
        let range: (start: Date, end: Date)? = {
            if appState.callsDatePreset == .custom {
                return (
                    DubaiCalendar.startOfDay(for: min(customStartDate, customEndDate)),
                    DubaiCalendar.endOfDay(for: max(customStartDate, customEndDate))
                )
            }
            return DubaiCalendar.range(for: appState.callsDatePreset)
        }()

        return callLogs.filter { call in
            if let outcomeFilter = appState.callsOutcomeFilter, call.outcome != outcomeFilter {
                return false
            }
            if let range, (call.callDate < range.start || call.callDate > range.end) {
                return false
            }
            if !query.isEmpty {
                let leadName = call.lead?.name ?? ""
                let leadPhone = call.lead?.phoneNumber ?? ""
                let leadNorm = call.lead?.normalizedPhone ?? ""
                let match = leadName.localizedCaseInsensitiveContains(query)
                    || leadPhone.localizedCaseInsensitiveContains(query)
                    || (!normQuery.isEmpty && leadNorm.contains(normQuery))
                    || call.notes.localizedCaseInsensitiveContains(query)
                if !match { return false }
            }
            return true
        }
    }

    var body: some View {
        @Bindable var bindableAppState = appState

        VStack(spacing: 0) {
            filterBar
            Divider()

            if filteredCalls.isEmpty {
                ContentUnavailableView {
                    Label(callLogs.isEmpty ? "No Calls Logged" : "No Matching Calls", systemImage: "phone.slash")
                } description: {
                    Text(callLogs.isEmpty ? "Log calls against leads to track outcomes and daily activity." : "Try adjusting your search or filters.")
                } actions: {
                    Button("Log Call") {
                        appState.activeSheet = .logCall(nil)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Table(filteredCalls) {
                    TableColumn("Date & Time (\(DubaiCalendar.shortTimeZoneLabel))") { call in
                        Text(DubaiCalendar.formatDateTime(call.callDate))
                            .monospacedDigit()
                    }
                    .width(min: 150, ideal: 170)

                    TableColumn("Lead") { call in
                        if let lead = call.lead {
                            Button(lead.name) {
                                appState.openLead(lead)
                            }
                            .buttonStyle(.link)
                        } else {
                            Text("Unknown Lead").foregroundStyle(.secondary)
                        }
                    }
                    .width(min: 140, ideal: 180)

                    TableColumn("Phone") { call in
                        Text(call.lead?.phoneNumber ?? "—")
                            .monospacedDigit()
                    }
                    .width(min: 110, ideal: 130)

                    TableColumn("Outcome") { call in
                        CallOutcomeBadge(outcome: call.outcome)
                    }
                    .width(min: 140, ideal: 160)

                    TableColumn("Notes") { call in
                        Text(call.notes.isEmpty ? "—" : call.notes)
                            .foregroundStyle(call.notes.isEmpty ? .tertiary : .primary)
                            .lineLimit(2)
                    }

                    TableColumn("Actions") { call in
                        HStack(spacing: 6) {
                            if let lead = call.lead {
                                Button("Open Lead") {
                                    appState.openLead(lead)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Button(role: .destructive) {
                                callToDelete = call
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .width(120)
                }
            }
        }
        .navigationTitle("Calls")
        .searchable(text: $bindableAppState.callsSearchText, prompt: "Search lead, phone, or notes")
        .confirmationDialog(
            "Delete Call Log?",
            isPresented: Binding(
                get: { callToDelete != nil },
                set: { if !$0 { callToDelete = nil } }
            ),
            presenting: callToDelete
        ) { call in
            Button("Delete Call Log", role: .destructive) {
                modelContext.delete(call)
                try? modelContext.save()
                appState.showToast("Call log deleted.")
                callToDelete = nil
            }
            Button("Cancel", role: .cancel) {
                callToDelete = nil
            }
        } message: { _ in
            Text("This call record will be permanently removed.")
        }
    }

    private var filterBar: some View {
        @Bindable var bindableAppState = appState

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Picker("Outcome", selection: $bindableAppState.callsOutcomeFilter) {
                    Text("All Outcomes").tag(Optional<CallOutcome>.none)
                    ForEach(CallOutcome.allCases) { outcome in
                        Text(outcome.rawValue).tag(Optional(outcome))
                    }
                }
                .frame(maxWidth: 220)

                Picker("Date", selection: $bindableAppState.callsDatePreset) {
                    ForEach(DateRangePreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .frame(maxWidth: 170)

                Spacer()

                if appState.callsOutcomeFilter != nil || appState.callsDatePreset != .allTime || !appState.callsSearchText.isEmpty {
                    Button("Reset") {
                        appState.callsSearchText = ""
                        appState.callsOutcomeFilter = nil
                        appState.callsDatePreset = .allTime
                    }
                    .buttonStyle(.borderless)
                }
            }

            if appState.callsDatePreset == .custom {
                HStack(spacing: 12) {
                    DatePicker("From", selection: $customStartDate, displayedComponents: .date).labelsHidden()
                    Text("to").foregroundStyle(.secondary)
                    DatePicker("To", selection: $customEndDate, displayedComponents: .date).labelsHidden()
                    Spacer()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }
}
