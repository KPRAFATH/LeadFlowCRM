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
