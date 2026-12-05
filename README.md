# LeadFlow CRM

Native macOS CRM application built with **Swift**, **SwiftUI**, and **SwiftData** (targeting macOS 14+), tailored for Dubai / UAE businesses using **AED** and **Asia/Dubai (GST)** dates.

## Features

- **Dashboard**: Real-time database-driven metrics and actionable lists for New / Uncalled leads, Today's & Overdue follow-ups, Calls made today, Sales & Payments collected today, Due/Overdue payments, and Upcoming reminders.
- **Leads**: Full CRUD, search by name/phone/company, filters by status/source/date, phone number normalization & duplicate detection, and complete Lead Detail screen.
- **Excel (.xlsx) & CSV Import**: Native Mac file picker, CoreXLSX `.xlsx` parsing, RFC-4180 `.csv` parsing, column mapping, live preview, duplicate handling (Skip / Update / Import Anyway), import summary counts, and Failed Rows CSV export.
- **Call Tracking**: Log calls with GST timestamp, outcomes (`Connected`, `No Answer`, `Busy`, `Callback Requested`, `Not Interested`, `Wrong Number`), notes, automatic `lastContactedAt` updates, and inline follow-up scheduling.
- **Follow-ups & Reminders**: Create, complete, reschedule, and cancel follow-ups with macOS local notifications (`UserNotifications`) and automatic de-duplication/cancellation.
- **Sales & Payments**: Mark leads as Won and create sales, record partial payments (`Cash`, `Bank Transfer`, `UPI`, `Card`, `Other`), optional installment schedules, overpayment confirmation, and automatic remaining balance calculation using exact integer fils (`Int64`).
- **Reports (GST)**: Daily Calls, Daily Sales, Payments Received, and Outstanding & Overdue Payments reports with date-range filters and Excel-compatible UTF-8 BOM CSV export.
- **Settings & Backup**: Configurable reminder window, notification preferences, local JSON backup export & restore, and reset confirmation.

## Building & Running in Xcode

1. Open `/Users/rafath/.gemini/antigravity/scratch/LeadFlowCRM/LeadFlowCRM.xcodeproj` in Xcode (Xcode 15+ / 16+ / 26+ on macOS 14+).
2. Wait for Swift Package Manager to resolve `CoreXLSX` (`https://github.com/CoreOffice/CoreXLSX.git`).
3. Select the **LeadFlowCRM** scheme and **My Mac** destination.
4. Press **⌘R** to build and run, or **⌘U** to run the unit test suite (`LeadFlowCRMTests`).

### Command-line Build & Test

```bash
xcodebuild -project LeadFlowCRM.xcodeproj -scheme LeadFlowCRM -destination 'platform=macOS' build
xcodebuild -project LeadFlowCRM.xcodeproj -scheme LeadFlowCRM -destination 'platform=macOS' test
```

## Office browser access

The host Mac needs macOS 15 or later. Keep LeadFlow CRM open, connected to the office network, and awake. Use a reserved private IPv4 address so the browser link stays the same. The listener binds to that address on TCP 8443. Allow incoming connections for LeadFlow CRM if macOS prompts.

1. Use an office HTTPS certificate for that IP if you already have one. Otherwise, run `bash scripts/create-office-certificate.sh 192.168.1.42` with the host Mac's actual private address. Choose an export password when prompted.
   From the mounted Office Hosting DMG, run `bash "/Volumes/LeadFlow CRM Office Hosting/create-office-certificate.sh" 192.168.1.42 "$HOME/Desktop/LeadFlowOfficeTLS"` instead.
2. On each office computer, have IT trust the office CA. When using the script, import **LeadFlowOfficeRoot.crt** into the browser's trusted roots or the OS trusted root store, depending on the browser. Distribute that file through a trusted channel. Keep the password and **LeadFlowOfficeHost.p12** on the host Mac.
3. Sign in to LeadFlow CRM as an administrator. In **Settings → Office Browser Hosting**, choose the host Mac's IP from **Detected addresses**, select the `.p12` certificate, enter its password, and click **Start Hosting**. Copy the displayed HTTPS address. If hosting cannot start, the same section shows a message explaining what to check.
4. On another computer on the same network, open that address and sign in with an account created in **Settings → Users & Access**. The server checks section permissions for each request. **Stop Hosting** closes browser sessions.

The browser uses the LeadFlow sidebar and dashboard layout. On phones, open **CRM sections** to switch pages, and read records as stacked cards. Browser pages cover the CRM sidebar sections and their core record entry and viewing tasks. Bulk import, backups, updates, and user administration are managed in the native app.

On the host Mac you can save CRM and certificate passwords in Keychain. Choose **Use Saved Password** and authenticate with macOS to fill a saved password. Browser sign-in uses the browser’s password manager.
