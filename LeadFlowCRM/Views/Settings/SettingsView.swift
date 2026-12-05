import AppKit
import SwiftData
import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(AppState.self) private var appState
    @Environment(AppSettings.self) private var settings
    @Environment(NotificationService.self) private var notificationService
    @Environment(SoftwareUpdateService.self) private var updateService
    @Environment(AuthSession.self) private var authSession
    @Environment(LANHosting.self) private var lanHosting

    @Query(sort: \Sale.saleDate, order: .reverse) private var sales: [Sale]
    @Query(sort: \Payment.paymentDate, order: .reverse) private var payments: [Payment]
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]

    @State private var pendingBackupPreview: LeadFlowBackupDTO?
    @State private var showRestoreConfirmation = false
    @State private var companyNameDraft = ""
    @State private var companyLogoDataDraft: Data?
    @State private var isEditingCompanyProfile = false
    @State private var showSaveCompanyConfirmation = false
    @State private var isEditingInvoiceStyle = false
    @State private var invoiceStyleDraft: InvoiceTemplateStyle = .classic
    @State private var invoiceAccentDraft: InvoiceAccentTheme = .blue
    @State private var invoiceHeaderDraft = "INVOICE"
    @State private var invoicePrefixDraft = "INV-"
    @State private var invoiceShowLogoDraft = true
    @State private var invoiceBankDetailsDraft = ""
    @State private var invoiceFooterDraft = ""
    @State private var showAddTemplateSheet = false
    @State private var newTemplateName = ""
    @State private var closingMonthDate = Date()
    @State private var errorMessage: String?
    @State private var showUserManagement = false
    @AppStorage("hosting.address") private var hostingAddress = ""
    @AppStorage("hosting.certificatePath") private var hostingCertificatePath = ""
    @State private var hostingPassword = ""
    @State private var saveHostingPassword = false
    @State private var hostingPasswordMessage: String?
    @State private var detectedHostingAddresses: [String] = []

    private var hostingCertificate: URL? {
        hostingCertificatePath.isEmpty ? nil : URL(fileURLWithPath: hostingCertificatePath)
    }

    private var officeHostingSection: some View {
        Section("Office Browser Hosting") {
            if let url = lanHosting.url {
                LabeledContent("Browser address") {
                    Link(url.absoluteString, destination: url).textSelection(.enabled)
                }
                Button("Copy browser address") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(url.absoluteString, forType: .string)
                }
                Button("Stop Hosting", role: .destructive) { lanHosting.stop() }
            } else if lanHosting.isStarting {
                ProgressView("Starting Hosting…").controlSize(.small)
                Button("Cancel", role: .cancel) { lanHosting.stop() }
            } else {
                TextField("This Mac’s private IPv4 address", text: $hostingAddress)
                Menu("Detected addresses") {
                    ForEach(detectedHostingAddresses, id: \.self) { address in
                        Button(address) { hostingAddress = address }
                    }
                    if detectedHostingAddresses.isEmpty { Text("No active private IPv4 address") }
                    Button("Refresh addresses") { refreshHostingAddresses() }
                }
                Button(hostingCertificate?.lastPathComponent ?? "Choose HTTPS Certificate (.p12)") {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.pkcs12]
                    if panel.runModal() == .OK, let url = panel.url, url.path != hostingCertificatePath {
                        hostingCertificatePath = url.path
                        hostingPassword = ""
                        hostingPasswordMessage = nil
                    }
                }
                SecureField("Certificate password", text: $hostingPassword)
                Toggle("Save certificate password in this Mac’s Keychain", isOn: $saveHostingPassword)
                if let certificate = hostingCertificate {
                    Menu("Saved Certificate Password") {
                        Button("Use Saved Password") { loadHostingPassword(certificate) }
                        Button("Forget Saved Password", role: .destructive) {
                            SavedPassword.reportErrors { try SavedPassword.remove(SavedPassword.certificate(certificate)) }
                            hostingPassword = ""
                            hostingPasswordMessage = nil
                        }
                    }
                }
                Button("Start Hosting") { startOfficeHosting() }
                    .buttonStyle(.borderedProminent)
            }
            if !lanHosting.message.isEmpty {
                Text(lanHosting.message).font(.callout)
                    .foregroundStyle(lanHosting.failed ? Color.red : Color.secondary)
                    .textSelection(.enabled)
            }
            if let hostingPasswordMessage {
                Text(hostingPasswordMessage).font(.callout).foregroundStyle(Color.red)
            }
            if lanHosting.url == nil && !lanHosting.isStarting {
                Text("Use the .p12 file created for this Mac. For another device to open the link, it must trust the office certificate authority.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { refreshHostingAddresses() }
    }

    private func refreshHostingAddresses() {
        detectedHostingAddresses = LANHosting.detectedAddresses()
        if detectedHostingAddresses.count == 1,
           !detectedHostingAddresses.contains(hostingAddress), let address = detectedHostingAddresses.first {
            hostingAddress = address
        }
    }

    private func startOfficeHosting() {
        hostingPasswordMessage = nil
        let certificate = hostingCertificate
        lanHosting.start(address: hostingAddress.trimmingCharacters(in: .whitespacesAndNewlines),
                         certificate: certificate, password: hostingPassword,
                         context: modelContext, admin: authSession.currentUser) {
            if saveHostingPassword, let certificate {
                do { try SavedPassword.save(hostingPassword, for: SavedPassword.certificate(certificate)) }
                catch { hostingPasswordMessage = "Hosting can continue, but the password could not be saved: \(error.localizedDescription)" }
            }
            hostingPassword = ""
        }
    }

    private func loadHostingPassword(_ certificate: URL) {
        Task {
            do {
                guard let saved = try await SavedPassword.loadForUse(SavedPassword.certificate(certificate)) else {
                    hostingPasswordMessage = "No saved password for this certificate."
                    return
                }
                guard hostingCertificate == certificate else { return }
                hostingPassword = saved
                hostingPasswordMessage = nil
            } catch {
                hostingPasswordMessage = "Could not read the saved password: \(error.localizedDescription)"
            }
        }
    }

    private var savedCompanyName: String {
        settings.companyName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasSavedCompanyProfile: Bool {
        !savedCompanyName.isEmpty || settings.companyLogoData != nil
    }

    private var draftLogoImage: NSImage? {
        guard let companyLogoDataDraft else { return nil }
        return NSImage(data: companyLogoDataDraft)
    }

    var body: some View {
        @Bindable var bindableSettings = settings

        Form {
            Section("Users & Access") {
                Button("Manage Users & Permissions") { showUserManagement = true }
                Text("Create user IDs, set passwords, and choose which sections each person can open.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            officeHostingSection
            Section("Software Updates") {
                LabeledContent("Current Version") {
                    Text("v\(updateService.currentVersion)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Toggle("Automatically check for updates", isOn: $bindableSettings.autoCheckUpdates)

                if updateService.isDownloading {
                    if let percent = updateService.downloadPercent {
                        ProgressView(value: Double(percent), total: 100) {
                            Text("Downloading update")
                        } currentValueLabel: {
                            Text("\(percent)%").monospacedDigit()
                        }
                    } else {
                        ProgressView("Downloading update")
                    }
                }

                if let status = updateService.statusMessage {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(updateService.latestInfo?.updateAvailable == true ? .orange : .secondary)
                }

                if let err = updateService.errorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let info = updateService.latestInfo, info.updateAvailable, !info.releaseNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(info.releaseNotes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            await updateService.checkForUpdates(settings: settings, notifications: notificationService)
                        }
                    } label: {
                        if updateService.isChecking {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Label("Check for Updates", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(updateService.isChecking || updateService.isInstalling)

                    if let info = updateService.latestInfo, info.updateAvailable, !info.downloadURL.isEmpty {
                        Button {
                            Task {
                                await updateService.downloadAndInstallUpdate(context: modelContext, appState: appState)
                            }
                        } label: {
                            if updateService.isInstalling {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Label("Download & Install v\(info.latestVersion)", systemImage: "arrow.down.circle.fill")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(updateService.isInstalling)
                    }

                    Spacer()
                }
            }

            Section {
                if hasSavedCompanyProfile && !isEditingCompanyProfile {
                    LabeledContent("Company Name") {
                        HStack(spacing: 10) {
                            Text(savedCompanyName.isEmpty ? "Not set" : savedCompanyName)
                                .fontWeight(savedCompanyName.isEmpty ? .regular : .medium)
                                .foregroundStyle(savedCompanyName.isEmpty ? .secondary : .primary)
                            Spacer()
                            Button {
                                companyNameDraft = savedCompanyName
                                companyLogoDataDraft = settings.companyLogoData
                                isEditingCompanyProfile = true
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    LabeledContent("Company Logo") {
                        HStack(spacing: 12) {
                            logoThumbnail(settings.companyLogoImage)
                            Text(settings.companyLogoImage == nil ? "No logo uploaded" : "Logo saved")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    LabeledContent("Company Name") {
                        TextField("Enter company name", text: $companyNameDraft)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                requestSaveCompanyProfile()
                            }
                    }

                    LabeledContent("Company Logo") {
                        HStack(spacing: 12) {
                            logoThumbnail(draftLogoImage)

                            Button("Choose Logo...") {
                                chooseCompanyLogoDraft()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if companyLogoDataDraft != nil {
                                Button("Remove", role: .destructive) {
                                    companyLogoDataDraft = nil
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        Spacer()
                        if hasSavedCompanyProfile {
                            Button("Cancel") {
                                companyNameDraft = savedCompanyName
                                companyLogoDataDraft = settings.companyLogoData
                                isEditingCompanyProfile = false
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Button("Save") {
                            requestSaveCompanyProfile()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(companyNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && companyLogoDataDraft == nil)
                    }
                }
            } header: {
                Text("Company Profile")
            }

            Section("Appearance") {
                Picker("Theme Mode", selection: $bindableSettings.appearanceMode) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Invoice Style") {
                if !isEditingInvoiceStyle {
                    LabeledContent("Template Style") {
                        HStack {
                            Text(settings.invoiceTemplateStyle.rawValue)
                            Spacer()
                            Button {
                                invoiceStyleDraft = settings.invoiceTemplateStyle
                                invoiceAccentDraft = settings.invoiceAccentTheme
                                invoiceHeaderDraft = settings.invoiceHeaderTitle
                                invoicePrefixDraft = settings.invoicePrefix
                                invoiceShowLogoDraft = settings.invoiceShowLogo
                                invoiceBankDetailsDraft = settings.invoiceBankDetails
                                invoiceFooterDraft = settings.invoiceFooterNotes
                                isEditingInvoiceStyle = true
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    LabeledContent("Accent Color") {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(settings.invoiceAccentTheme.color)
                                .frame(width: 10, height: 10)
                            Text(settings.invoiceAccentTheme.rawValue)
                        }
                    }
                    LabeledContent("Header Title") {
                        Text(settings.invoiceHeaderTitle)
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("Invoice Prefix") {
                        Text(settings.invoicePrefix)
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("Show Company Logo") {
                        Text(settings.invoiceShowLogo ? "Yes" : "No")
                            .foregroundStyle(.secondary)
                    }

                    if !settings.customInvoiceTemplates.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Saved Templates")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            ForEach(settings.customInvoiceTemplates) { template in
                                HStack(spacing: 8) {
                                    Text(template.name)
                                        .fontWeight(.medium)
                                    Text("(\(template.templateStyleRaw) • \(template.accentThemeRaw))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Apply") {
                                        settings.applyInvoiceTemplate(template)
                                        appState.showToast("Applied template \"\(template.name)\".")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button(role: .destructive) {
                                        settings.deleteInvoiceTemplate(id: template.id)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        Button {
                            newTemplateName = ""
                            invoiceStyleDraft = settings.invoiceTemplateStyle
                            invoiceAccentDraft = settings.invoiceAccentTheme
                            invoiceHeaderDraft = settings.invoiceHeaderTitle
                            invoicePrefixDraft = settings.invoicePrefix
                            invoiceShowLogoDraft = settings.invoiceShowLogo
                            invoiceBankDetailsDraft = settings.invoiceBankDetails
                            invoiceFooterDraft = settings.invoiceFooterNotes
                            showAddTemplateSheet = true
                        } label: {
                            Label("Add Template", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                } else {
                    Picker("Template Style", selection: $invoiceStyleDraft) {
                        ForEach(InvoiceTemplateStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    Picker("Accent Color", selection: $invoiceAccentDraft) {
                        ForEach(InvoiceAccentTheme.allCases) { accent in
                            Text(accent.rawValue).tag(accent)
                        }
                    }
                    TextField("Invoice Header Title (e.g. TAX INVOICE)", text: $invoiceHeaderDraft)
                    TextField("Invoice Number Prefix (e.g. INV-)", text: $invoicePrefixDraft)
                    Toggle("Show Company Logo on Invoice", isOn: $invoiceShowLogoDraft)
                    TextField("Bank / Payment Details (optional)", text: $invoiceBankDetailsDraft, axis: .vertical)
                        .lineLimit(2...4)
                    TextField("Footer / Terms Note", text: $invoiceFooterDraft, axis: .vertical)
                        .lineLimit(2...4)

                    HStack {
                        Spacer()
                        Button("Cancel") {
                            isEditingInvoiceStyle = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Save") {
                            settings.invoiceTemplateStyle = invoiceStyleDraft
                            settings.invoiceAccentTheme = invoiceAccentDraft
                            settings.invoiceHeaderTitle = invoiceHeaderDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "INVOICE" : invoiceHeaderDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            settings.invoicePrefix = invoicePrefixDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            settings.invoiceShowLogo = invoiceShowLogoDraft
                            settings.invoiceBankDetails = invoiceBankDetailsDraft
                            settings.invoiceFooterNotes = invoiceFooterDraft
                            isEditingInvoiceStyle = false
                            appState.showToast("Invoice style updated.")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }

            Section("Monthly Closing") {
                DatePicker("Select Month", selection: $closingMonthDate, displayedComponents: [.date])
                    .environment(\.timeZone, DubaiCalendar.timeZone)

                let monthSummary = monthlySummary(for: closingMonthDate)
                LabeledContent("Month") {
                    HStack(spacing: 8) {
                        Text(monthSummary.label)
                            .fontWeight(.medium)
                        if settings.isMonthClosed(monthSummary.key) {
                            StatusPill(text: "Closed", color: .red, icon: "lock.fill")
                        } else {
                            StatusPill(text: "Open", color: .green, icon: "lock.open")
                        }
                    }
                }
                LabeledContent("Total Sales") {
                    Text(AEDCurrency.formatFils(monthSummary.salesFils)).monospacedDigit()
                }
                LabeledContent("Collected Payments") {
                    Text(AEDCurrency.formatFils(monthSummary.collectedFils)).monospacedDigit()
                }
                LabeledContent("Total Expenses") {
                    Text(AEDCurrency.formatFils(monthSummary.expensesFils)).monospacedDigit()
                }
                LabeledContent("Net Profit / (Loss)") {
                    Text(AEDCurrency.formatFils(monthSummary.netProfitFils))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(monthSummary.netProfitFils >= 0 ? .green : .red)
                }

                HStack {
                    Spacer()
                    Group {
                        if settings.isMonthClosed(monthSummary.key) {
                            Button("Reopen Month") {
                                settings.reopenMonth(monthSummary.key)
                                appState.showToast("Reopened \(monthSummary.label).")
                            }
                            .buttonStyle(.bordered)
                        } else {
                            Button("Close Month") {
                                settings.closeMonth(monthSummary.key)
                                appState.showToast("Closed \(monthSummary.label) — Net Profit \(AEDCurrency.formatFils(monthSummary.netProfitFils)).")
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }

                if !settings.closedMonthKeys.isEmpty {
                    LabeledContent("Closed Months") {
                        Text(settings.closedMonthKeys.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Reminders & Timezone") {
                Picker("Time Zone Source", selection: $bindableSettings.useSystemTimeZone) {
                    Text("Automatic (Mac System Timezone)").tag(true)
                    Text("Gulf Standard Time (UTC+04:00)").tag(false)
                }

                LabeledContent("Active Timezone") {
                    Text(DubaiCalendar.displayTimeZoneDescription)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Currency Format") {
                    Text("UAE Dirham (AED)")
                        .foregroundStyle(.secondary)
                }

                Stepper(
                    "Upcoming Reminder Window: \(settings.reminderWindowDays) days",
                    value: $bindableSettings.reminderWindowDays,
                    in: 1...30
                )
            }

            Section("macOS Notifications") {
                LabeledContent("System Permission") {
                    HStack(spacing: 10) {
                        Text(permissionLabel)
                            .foregroundStyle(permissionColor)
                        if notificationService.authorizationStatus == .notDetermined {
                            Button("Enable Notifications") {
                                Task {
                                    _ = await notificationService.requestPermissionIfNeeded()
                                    await notificationService.syncAllNotifications(context: modelContext, settings: settings)
                                }
                            }
                        } else if notificationService.authorizationStatus == .denied {
                            Button("Refresh") {
                                Task {
                                    await notificationService.refreshAuthorizationStatus()
                                    if notificationService.isAuthorized {
                                        await notificationService.syncAllNotifications(context: modelContext, settings: settings)
                                        appState.showToast("Notifications enabled.")
                                    }
                                }
                            }
                            Button("Open System Settings") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        } else {
                            Button("Send Test") {
                                Task {
                                    let sent = await notificationService.sendTestNotification()
                                    if sent {
                                        appState.showToast("Test notification scheduled.")
                                    } else {
                                        appState.showToast("Notifications are not allowed.", kind: .error)
                                    }
                                }
                            }
                        }
                    }
                }

                Toggle("Enable local notifications", isOn: $bindableSettings.notificationsEnabled)
                Toggle("Follow-up due reminders", isOn: $bindableSettings.followUpNotificationsEnabled)
                    .disabled(!settings.notificationsEnabled)
                Toggle("Payment due reminders", isOn: $bindableSettings.paymentNotificationsEnabled)
                    .disabled(!settings.notificationsEnabled)

                Picker("Follow-up Reminder Lead Time", selection: $bindableSettings.reminderLeadMinutes) {
                    Text("At due time").tag(0)
                    Text("15 minutes before").tag(15)
                    Text("30 minutes before").tag(30)
                    Text("1 hour before").tag(60)
                }
                .disabled(!settings.notificationsEnabled || !settings.followUpNotificationsEnabled)

                Picker("Payment Reminder Time (\(DubaiCalendar.shortTimeZoneLabel))", selection: $bindableSettings.defaultPaymentReminderHour) {
                    Text("9:00 AM \(DubaiCalendar.shortTimeZoneLabel)").tag(9)
                    Text("10:00 AM \(DubaiCalendar.shortTimeZoneLabel)").tag(10)
                    Text("11:00 AM \(DubaiCalendar.shortTimeZoneLabel)").tag(11)
                    Text("2:00 PM \(DubaiCalendar.shortTimeZoneLabel)").tag(14)
                }
                .disabled(!settings.notificationsEnabled || !settings.paymentNotificationsEnabled)

                Button("Resync Scheduled Notifications Now") {
                    Task {
                        await notificationService.syncAllNotifications(context: modelContext, settings: settings)
                        appState.showToast("Scheduled notifications synced.")
                    }
                }
            }

            Section("Local Backup & Restore") {
                HStack(spacing: 12) {
                    Button {
                        exportBackup()
                    } label: {
                        Label("Export Backup (JSON)", systemImage: "externaldrive.badge.plus")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        exportExcelBackup()
                    } label: {
                        Label("Export to Excel (.xlsx)", systemImage: "tablecells")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        selectBackupToRestore()
                    } label: {
                        Label("Restore from Backup...", systemImage: "arrow.counterclockwise.circle")
                    }
                    .buttonStyle(.bordered)
                }

                Text("Export JSON for full backup & restore, or export to Excel (.xlsx) for a multi-sheet workbook of Leads, Calls, Follow-ups, Sales, and Payments.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .sheet(isPresented: $showUserManagement) { UserManagementView() }
        .onChange(of: settings.notificationsEnabled) { _, _ in resyncNotifications() }
        .onChange(of: settings.followUpNotificationsEnabled) { _, _ in resyncNotifications() }
        .onChange(of: settings.paymentNotificationsEnabled) { _, _ in resyncNotifications() }
        .onChange(of: settings.reminderLeadMinutes) { _, _ in resyncNotifications() }
        .onChange(of: settings.defaultPaymentReminderHour) { _, _ in resyncNotifications() }
        .onChange(of: settings.useSystemTimeZone) { _, _ in
            resyncNotifications()
            appState.showToast("Timezone updated to \(DubaiCalendar.displayTimeZoneDescription).")
        }
        .sheet(isPresented: $showAddTemplateSheet) {
            VStack(spacing: 0) {
                HStack {
                    Text("Add Invoice Template")
                        .font(.headline)
                    Spacer()
                    Button("Cancel") { showAddTemplateSheet = false }
                        .keyboardShortcut(.cancelAction)
                }
                .padding()

                Divider()

                Form {
                    Section("Template Info") {
                        TextField("Template Name * (e.g. Corporate Blue)", text: $newTemplateName)
                        Picker("Template Style", selection: $invoiceStyleDraft) {
                            ForEach(InvoiceTemplateStyle.allCases) { style in
                                Text(style.rawValue).tag(style)
                            }
                        }
                        Picker("Accent Color", selection: $invoiceAccentDraft) {
                            ForEach(InvoiceAccentTheme.allCases) { accent in
                                Text(accent.rawValue).tag(accent)
                            }
                        }
                        TextField("Invoice Header Title", text: $invoiceHeaderDraft)
                        TextField("Invoice Prefix", text: $invoicePrefixDraft)
                        Toggle("Show Company Logo", isOn: $invoiceShowLogoDraft)
                        TextField("Bank / Payment Details", text: $invoiceBankDetailsDraft, axis: .vertical)
                            .lineLimit(2...3)
                        TextField("Footer / Terms Note", text: $invoiceFooterDraft, axis: .vertical)
                            .lineLimit(2...3)
                    }
                }
                .formStyle(.grouped)

                Divider()

                HStack {
                    Spacer()
                    Button("Save Template") {
                        let trimmedName = newTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmedName.isEmpty else { return }
                        let tpl = CustomInvoiceTemplate(
                            name: trimmedName,
                            templateStyleRaw: invoiceStyleDraft.rawValue,
                            accentThemeRaw: invoiceAccentDraft.rawValue,
                            headerTitle: invoiceHeaderDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "INVOICE" : invoiceHeaderDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                            prefix: invoicePrefixDraft.trimmingCharacters(in: .whitespacesAndNewlines),
                            showLogo: invoiceShowLogoDraft,
                            bankDetails: invoiceBankDetailsDraft,
                            footerNotes: invoiceFooterDraft
                        )
                        settings.addInvoiceTemplate(tpl)
                        showAddTemplateSheet = false
                        appState.showToast("Saved & applied template \"\(trimmedName)\".")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newTemplateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
                .padding()
            }
            .frame(width: 470, height: 500)
        }
        .onAppear {
            companyNameDraft = savedCompanyName
            companyLogoDataDraft = settings.companyLogoData
            invoiceStyleDraft = settings.invoiceTemplateStyle
            invoiceAccentDraft = settings.invoiceAccentTheme
            invoiceHeaderDraft = settings.invoiceHeaderTitle
            invoicePrefixDraft = settings.invoicePrefix
            invoiceShowLogoDraft = settings.invoiceShowLogo
            invoiceBankDetailsDraft = settings.invoiceBankDetails
            invoiceFooterDraft = settings.invoiceFooterNotes
        }
        .task {
            await notificationService.refreshAuthorizationStatus()
        }
        .confirmationDialog(
            "Save Company Profile?",
            isPresented: $showSaveCompanyConfirmation
        ) {
            Button("Confirm & Save") {
                commitCompanyProfile()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let trimmed = companyNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            let nameDesc = trimmed.isEmpty ? "No company name" : "Company Name: \(trimmed)"
            let logoDesc = companyLogoDataDraft == nil ? "No logo" : "Logo attached"
            Text("Save \(nameDesc) (\(logoDesc))?")
        }
        .confirmationDialog(
            "Restore Backup?",
            isPresented: $showRestoreConfirmation,
            presenting: pendingBackupPreview
        ) { backup in
            Button("Replace All Data & Restore", role: .destructive) {
                performRestore(backup, replaceExisting: true)
            }
            Button("Merge with Existing Data") {
                performRestore(backup, replaceExisting: false)
            }
            Button("Cancel", role: .cancel) {
                pendingBackupPreview = nil
            }
        } message: { backup in
            Text("Backup from \(DubaiCalendar.formatDateTime(backup.exportedAt)) contains \(backup.leads.count) leads, \(backup.callLogs.count) calls, \(backup.followUps.count) follow-ups, \(backup.sales.count) sales, and \(backup.payments.count) payments.")
        }
    }

    private var permissionLabel: String {
        switch notificationService.authorizationStatus {
        case .authorized: return "Allowed"
        case .provisional: return "Provisional"
        case .denied: return "Denied (In-app reminders active)"
        case .notDetermined: return "Not Requested"
        @unknown default: return "Unknown"
        }
    }

    private var permissionColor: Color {
        switch notificationService.authorizationStatus {
        case .authorized, .provisional: return .green
        case .denied: return .orange
        case .notDetermined: return .secondary
        @unknown default: return .secondary
        }
    }

    private func resyncNotifications() {
        Task {
            await notificationService.syncAllNotifications(context: modelContext, settings: settings)
        }
    }

    @ViewBuilder
    private func monthlySummary(for date: Date) -> (key: String, label: String, salesFils: Int64, collectedFils: Int64, expensesFils: Int64, netProfitFils: Int64) {
        let cal = DubaiCalendar.calendar
        let comps = cal.dateComponents([.year, .month], from: date)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let key = String(format: "%04d-%02d", year, month)
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        formatter.timeZone = DubaiCalendar.timeZone
        let label = formatter.string(from: date)

        let start = cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? date
        let end = cal.date(byAdding: DateComponents(month: 1, second: -1), to: start) ?? date

        let monthSales = sales.filter { $0.saleDate >= start && $0.saleDate <= end }.reduce(0) { $0 + $1.totalAmountPaise }
        let monthCollected = payments.filter { $0.paymentDate >= start && $0.paymentDate <= end }.reduce(0) { $0 + $1.amountPaise }
        let monthExpenses = expenses.filter { $0.date >= start && $0.date <= end }.reduce(0) { $0 + $1.amountFils }
        return (key, label, monthSales, monthCollected, monthExpenses, monthSales - monthExpenses)
    }

    @ViewBuilder
    private func logoThumbnail(_ image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(.separator, lineWidth: 0.75)
                )
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(.quaternary)
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: "building.2")
                        .foregroundStyle(.secondary)
                }
        }
    }

    private func requestSaveCompanyProfile() {
        let trimmed = companyNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || companyLogoDataDraft != nil else { return }
        showSaveCompanyConfirmation = true
    }

    private func commitCompanyProfile() {
        settings.companyName = companyNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.companyLogoData = companyLogoDataDraft
        isEditingCompanyProfile = false
        appState.showToast("Company profile saved.")
    }

    private func chooseCompanyLogoDraft() {
        errorMessage = nil
        guard let url = MacFilePicker.pickImageFile() else { return }
        do {
            companyLogoDataDraft = try AppSettings.processedLogoData(from: url)
        } catch {
            errorMessage = "Could not load logo image: \(error.localizedDescription)"
        }
    }

    private func exportBackup() {
        errorMessage = nil
        do {
            let data = try BackupService.exportBackupData(context: modelContext)
            let stamp = DubaiCalendar.dayKey(for: Date())
            if let url = try MacFilePicker.saveJSONFile(
                defaultFileName: "LeadFlowCRM-Backup-\(stamp).json",
                data: data
            ) {
                appState.showToast("Backup saved to \(url.lastPathComponent).")
            }
        } catch {
            errorMessage = "Backup export failed: \(error.localizedDescription)"
        }
    }

    private func exportExcelBackup() {
        errorMessage = nil
        do {
            let data = try ExcelBackupService.exportBackupXLSX(context: modelContext)
            let stamp = DubaiCalendar.dayKey(for: Date())
            if let url = try MacFilePicker.saveXLSXFile(
                defaultFileName: "LeadFlowCRM-Backup-\(stamp).xlsx",
                data: data
            ) {
                appState.showToast("Excel backup saved to \(url.lastPathComponent).")
            }
        } catch {
            errorMessage = "Excel backup failed: \(error.localizedDescription)"
        }
    }

    private func selectBackupToRestore() {
        errorMessage = nil
        guard let url = MacFilePicker.pickJSONBackupFile() else { return }
        do {
            let data = try MacFilePicker.readData(fromSecurityScopedURL: url)
            let decoded = try BackupService.decodeBackup(from: data)
            pendingBackupPreview = decoded
            showRestoreConfirmation = true
        } catch {
            errorMessage = "Could not read backup file: \(error.localizedDescription)"
        }
    }

    private func performRestore(_ backup: LeadFlowBackupDTO, replaceExisting: Bool) {
        errorMessage = nil
        do {
            try BackupService.restoreBackup(backup, context: modelContext, replaceExisting: replaceExisting)
            appState.selectedLeadID = nil
            appState.selectedSaleID = nil
            appState.selectedFollowUpID = nil
            Task {
                await notificationService.syncAllNotifications(context: modelContext, settings: settings)
            }
            appState.showToast("Restored \(backup.leads.count) leads and \(backup.sales.count) sales.")
        } catch {
            errorMessage = "Restore failed: \(error.localizedDescription)"
        }
        pendingBackupPreview = nil
    }
}
