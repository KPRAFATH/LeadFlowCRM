import SwiftUI

struct SearchableLeadPicker: View {
    let leads: [Lead]
    @Binding var selectedLeadID: UUID?
    var onSelect: ((Lead) -> Void)? = nil

    @State private var searchText = ""

    private var hasSearchQuery: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filteredLeads: [Lead] {
        guard hasSearchQuery else { return [] }
        return Self.filterLeads(leads, query: searchText)
    }

    private var selectedLead: Lead? {
        guard let selectedLeadID else { return nil }
        return leads.first { $0.id == selectedLeadID }
    }

    static func matches(_ lead: Lead, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }

        if lead.name.localizedCaseInsensitiveContains(trimmed)
            || lead.phoneNumber.localizedCaseInsensitiveContains(trimmed)
            || lead.company.localizedCaseInsensitiveContains(trimmed)
            || lead.job.localizedCaseInsensitiveContains(trimmed)
            || lead.nationality.localizedCaseInsensitiveContains(trimmed) {
            return true
        }

        let queryDigits = trimmed.filter(\.isNumber)
        guard !queryDigits.isEmpty else { return false }

        let leadDigits = lead.phoneNumber.filter(\.isNumber)
        let normQuery = PhoneNumberNormalizer.normalize(trimmed)
        let queryWithoutZero = queryDigits.hasPrefix("0") ? String(queryDigits.dropFirst()) : queryDigits

        return (!normQuery.isEmpty && lead.normalizedPhone.contains(normQuery))
            || leadDigits.contains(queryDigits)
            || (!queryWithoutZero.isEmpty && lead.normalizedPhone.contains(queryWithoutZero))
    }

    static func filterLeads(_ leads: [Lead], query: String) -> [Lead] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return leads }
        return leads.filter { matches($0, query: trimmed) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.tertiary)
                TextField("", text: $searchText, prompt: Text("Search").foregroundStyle(.tertiary))
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(.separator, lineWidth: 0.75)
            )

            if let selected = selectedLead {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Selected: \(selected.name) (\(selected.phoneNumber))")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Button("Clear") {
                        selectedLeadID = nil
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
            }

            if hasSearchQuery {
                if leads.isEmpty {
                    Text("No leads found. Create or import leads first.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                } else if filteredLeads.isEmpty {
                    Text("No leads matching \"\(searchText)\".")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(filteredLeads) { lead in
                                let isSelected = lead.id == selectedLeadID
                                Button {
                                    selectedLeadID = lead.id
                                    onSelect?(lead)
                                    searchText = ""
                                } label: {
                                    HStack(spacing: 8) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(lead.name)
                                                .font(.callout.weight(isSelected ? .semibold : .regular))
                                                .foregroundStyle(.primary)
                                            Text(detailLine(for: lead))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        if lead.isClient {
                                            StatusPill(text: "Customer", color: .green, icon: "person.crop.circle.badge.checkmark")
                                        } else if lead.isProspect {
                                            StatusPill(text: "Prospect", color: .teal, icon: "person.crop.circle.badge.clock")
                                        } else if lead.noAnswerCount > 0 {
                                            StatusPill(text: "No Answer ×\(lead.noAnswerCount)", color: .orange, icon: "phone.down")
                                        } else {
                                            LeadStatusBadge(status: lead.status)
                                        }
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.caption.bold())
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        isSelected ? Color.accentColor.opacity(0.14) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6)
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                    }
                    .frame(maxHeight: 150)
                    .background(.background, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(.separator.opacity(0.7), lineWidth: 0.75)
                    )
                }
            }
        }
    }

    private func detailLine(for lead: Lead) -> String {
        [lead.phoneNumber, lead.company, lead.job]
            .filter { !$0.isEmpty }
            .joined(separator: " • ")
    }
}
