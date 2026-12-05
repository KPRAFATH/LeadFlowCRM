import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(SoftwareUpdateService.self) private var updateService
    @Environment(AuthSession.self) private var authSession

    @Query private var leads: [Lead]
    @Query private var followUps: [FollowUp]
    @Query private var sales: [Sale]

    private func isVisibleLead(_ lead: Lead?) -> Bool {
        guard let lead else { return authSession.currentUser?.isAdmin ?? true }
        return authSession.currentUser?.canViewLead(lead) ?? true
    }

    private var uncalledCount: Int {
        leads.filter { $0.isInLeadsPool && $0.noAnswerCount > 0 && isVisibleLead($0) }.count
    }

    private var prospectsCount: Int {
        leads.filter { $0.isProspect && isVisibleLead($0) }.count
    }

    private var dueAndOverdueFollowUpsCount: Int {
        let now = Date()
        return followUps.filter { !$0.notes.hasPrefix("[Meeting]") && isVisibleLead($0.lead) && ($0.isOverdue(reference: now) || $0.isDueToday(reference: now)) }.count
    }

    private var dueAndOverdueMeetingsCount: Int {
        let now = Date()
        return followUps.filter { $0.notes.hasPrefix("[Meeting]") && isVisibleLead($0.lead) && ($0.isOverdue(reference: now) || $0.isDueToday(reference: now)) }.count
    }

    private var overdueSalesCount: Int {
        let now = Date()
        return sales.filter { isVisibleLead($0.lead) && ($0.isPaymentOverdue(reference: now) || $0.isPaymentDueToday(reference: now)) }.count
    }

    var body: some View {
        @Bindable var bindableAppState = appState
        @Bindable var bindableUpdateService = updateService

        NavigationSplitView {
            List(SidebarItem.mainMenuItems.filter { authSession.currentUser?.canAccess($0) == true }, selection: $bindableAppState.selectedSidebarItem) { item in
                NavigationLink(value: item) {
                    HStack {
                        Label(item.rawValue, systemImage: item.icon)
                        Spacer()
                        badgeCount(for: item)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 215, ideal: 240, max: 285)
            .listStyle(.sidebar)
            .safeAreaInset(edge: .top) {
                let trimmedCompany = settings.companyName.trimmingCharacters(in: .whitespacesAndNewlines)
                HStack(spacing: 12) {
                    if let logo = settings.companyLogoImage {
                        Image(nsImage: logo)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(.separator.opacity(0.4), lineWidth: 0.5)
                            )
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        if !trimmedCompany.isEmpty {
                            Text(trimmedCompany)
                                .font(.system(size: 16, weight: .bold))
                                .lineLimit(2)
                                .minimumScaleFactor(0.8)
                        }
                        Text(DubaiCalendar.formatDate(Date()))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("LeadFlow CRM")
                            .font(.caption.weight(.semibold))
                        Text("by kprafath")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    if authSession.currentUser?.isAdmin == true {
                        Button {
                            appState.selectedSidebarItem = .settings
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: 13))
                                .foregroundStyle(
                                    appState.selectedSidebarItem == .settings
                                        ? AnyShapeStyle(Color.accentColor)
                                        : AnyShapeStyle(.tertiary)
                                )
                                .padding(4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Settings")
                    }
                    Button("Sign Out") {
                        appState.activeSheet = nil
                        appState.selectedSidebarItem = .dashboard
                        authSession.signOut()
                    }
                    .font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlay(alignment: .bottom) {
            if let toast = appState.toast {
                ToastBanner(message: toast) {
                    appState.toast = nil
                }
                .padding(.bottom, 18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: appState.toast)
        .onAppear {
            if let user = authSession.currentUser, !user.canAccess(appState.selectedSidebarItem) {
                appState.selectedSidebarItem = SidebarItem.mainMenuItems.first(where: user.canAccess) ?? .dashboard
            }
        }
        .sheet(item: $bindableAppState.activeSheet) { sheet in
            switch sheet {
            case .addLead:
                LeadFormSheet(existingLead: nil)
            case .editLead(let lead):
                LeadFormSheet(existingLead: lead)
            case .importLeads:
                LeadImportSheet()
            case .logCall(let lead):
                LogCallSheet(preselectedLead: lead)
            case .markNoAnswer(let lead):
                MarkNoAnswerSheet(lead: lead)
            case .markLost(let lead, let initialReason):
                MarkLostSheet(lead: lead, initialReason: initialReason)
            case .moveToProspect(let lead):
                MoveToProspectSheet(lead: lead)
            case .prospectAction(let lead, let kind):
                ProspectActionSheet(lead: lead, kind: kind)
            case .addFollowUp(let lead):
                FollowUpFormSheet(preselectedLead: lead, existingFollowUp: nil)
            case .editFollowUp(let followUp):
                FollowUpFormSheet(preselectedLead: followUp.lead, existingFollowUp: followUp)
            case .createSale(let lead, let markAsWon):
                CreateSaleSheet(preselectedLead: lead, markLeadAsWon: markAsWon)
            case .recordPayment(let sale):
                RecordPaymentSheet(sale: sale)
            case .generateInvoice(let sale):
                InvoicePreviewSheet(sale: sale)
            }
        }
        .alert(
            "Software Update Available",
            isPresented: $bindableUpdateService.showUpdatePrompt
        ) {
            if authSession.currentUser?.isAdmin == true {
                Button("Open Software Updates") {
                    appState.selectedSidebarItem = .settings
                }
            }
            Button("Later", role: .cancel) { }
        } message: {
            if let info = updateService.latestInfo {
                Text("LeadFlow CRM v\(info.latestVersion) is available (you have v\(info.currentVersion)).\n\nA safety backup will be created before updating.\n\n\(info.releaseNotes)")
            }
        }
    }

    @ViewBuilder
    private func badgeCount(for item: SidebarItem) -> some View {
        switch item {
        case .leads:
            if uncalledCount > 0 {
                badgePill("\(uncalledCount)", color: .orange)
            }
        case .followUps:
            if dueAndOverdueFollowUpsCount > 0 {
                badgePill("\(dueAndOverdueFollowUpsCount)", color: .orange)
            }
        case .scheduleMeeting:
            if dueAndOverdueMeetingsCount > 0 {
                badgePill("\(dueAndOverdueMeetingsCount)", color: .blue)
            }
        case .payments:
            if overdueSalesCount > 0 {
                badgePill("\(overdueSalesCount)", color: .red)
            }
        default:
            EmptyView()
        }
    }

    private func badgePill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .monospacedDigit()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    @ViewBuilder
    private var detailContent: some View {
        if authSession.currentUser?.canAccess(appState.selectedSidebarItem) != true {
            ContentUnavailableView("No Access", systemImage: "lock", description: Text("Ask an administrator for access to this section."))
        } else {
            switch appState.selectedSidebarItem {
        case .dashboard:
            DashboardView()
        case .leads:
            LeadsListView()
        case .prospects:
            ProspectsView()
        case .scheduleMeeting:
            ScheduleMeetingView()
        case .clients:
            ClientsView()
        case .followUps:
            FollowUpsView()
        case .calls:
            CallsView()
        case .sales:
            SalesView()
        case .invoices:
            SalesPaymentsView(fixedSection: .invoices)
        case .payments:
            SalesPaymentsView(fixedSection: .payments)
        case .expenses:
            ExpensesView()
        case .chartOfAccounts:
            ChartOfAccountsView()
        case .salesAndPayments:
            SalesPaymentsView()
        case .reports:
            ReportsView()
        case .settings:
            SettingsView()
            }
        }
    }
}
