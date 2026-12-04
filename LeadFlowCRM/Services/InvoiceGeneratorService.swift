import AppKit
import Foundation

enum InvoiceGeneratorService {
    static func suggestedInvoiceNumber(existingSales: [Sale], prefix customPrefix: String = "INV-", referenceDate: Date = Date()) -> String {
        let year = DubaiCalendar.calendar.component(.year, from: referenceDate)
        let cleanPrefix = customPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = cleanPrefix.isEmpty ? "INV-\(year)-" : "\(cleanPrefix)\(year)-"

        var maxSeq = existingSales.count
        for sale in existingSales {
            let trimmed = sale.invoiceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if let lastPart = trimmed.split(separator: "-").last, let num = Int(lastPart) {
                maxSeq = max(maxSeq, num)
            }
        }
        return "\(prefix)\(String(format: "%04d", maxSeq + 1))"
    }

    static func resolvedInvoiceNumber(for sale: Sale) -> String {
        let trimmed = sale.invoiceNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let year = DubaiCalendar.calendar.component(.year, from: sale.saleDate)
        let suffix = String(sale.id.uuidString.prefix(4)).uppercased()
        return "INV-\(year)-\(suffix)"
    }

    static func resolvedDescription(for sale: Sale) -> String {
        let notes = sale.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty { return notes }
        let product = sale.lead?.productOrService.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !product.isEmpty { return product }
        return "Sales & Services"
    }

    static func renderInvoicePDF(
        for sale: Sale,
        companyName: String,
        companyLogo: NSImage?,
        invoiceNumberOverride: String? = nil,
        descriptionOverride: String? = nil,
        style: InvoiceTemplateStyle = .classic,
        accentTheme: InvoiceAccentTheme = .blue,
        headerTitle: String = "INVOICE",
        showLogo: Bool = true,
        bankDetails: String = "",
        footerNotes: String = ""
    ) -> Data {
        let pageWidth: CGFloat = 595.28  // A4 width in points
        let pageHeight: CGFloat = 841.89 // A4 height in points
        let margin: CGFloat = 44
        let contentWidth = pageWidth - margin * 2

        let pdfData = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)

        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let cgContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }

        let invoiceNo: String = {
            let candidate = invoiceNumberOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return candidate.isEmpty ? resolvedInvoiceNumber(for: sale) : candidate
        }()
        let descriptionText: String = {
            let candidate = descriptionOverride?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return candidate.isEmpty ? resolvedDescription(for: sale) : candidate
        }()

        let resolvedCompany = companyName.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayCompany = resolvedCompany.isEmpty ? "LeadFlow CRM" : resolvedCompany

        let accentColor: NSColor = {
            if style == .minimal {
                return NSColor(calibratedWhite: 0.2, alpha: 1.0)
            }
            switch accentTheme {
            case .blue: return NSColor(calibratedRed: 0.08, green: 0.36, blue: 0.68, alpha: 1.0)
            case .teal: return NSColor.systemTeal
            case .indigo: return NSColor.systemIndigo
            case .slate: return NSColor.darkGray
            case .green: return NSColor.systemGreen
            }
        }()
        let darkText = NSColor(calibratedWhite: 0.12, alpha: 1.0)
        let secondaryText = NSColor(calibratedWhite: 0.42, alpha: 1.0)
        let borderColor = NSColor(calibratedWhite: 0.85, alpha: 1.0)
        let lightFill = NSColor(calibratedWhite: 0.96, alpha: 1.0)

        cgContext.beginPDFPage(nil)
        let graphicsContext = NSGraphicsContext(cgContext: cgContext, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphicsContext

        // Flip CGContext so y=0 is top-left for clean top-to-bottom layout
        cgContext.translateBy(x: 0, y: pageHeight)
        cgContext.scaleBy(x: 1, y: -1)

        var y: CGFloat = margin
        if style == .modern {
            fillRect(CGRect(x: 0, y: 0, width: pageWidth, height: 10), color: accentColor, radius: 0)
        }

        // Header: Logo + Company Name (Left) & INVOICE metadata (Right)
        var leftX = margin
        if showLogo, let logo = companyLogo {
            let logoRect = CGRect(x: leftX, y: y, width: 52, height: 52)
            let path = NSBezierPath(roundedRect: logoRect, xRadius: 10, yRadius: 10)
            NSGraphicsContext.current?.saveGraphicsState()
            path.addClip()
            logo.draw(in: logoRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
            NSGraphicsContext.current?.restoreGraphicsState()
            leftX += 64
        }

        drawText(
            displayCompany,
            in: CGRect(x: leftX, y: y + 4, width: 260, height: 28),
            font: .systemFont(ofSize: 20, weight: .bold),
            color: darkText
        )
        drawText(
            "Issued via LeadFlow CRM",
            in: CGRect(x: leftX, y: y + 32, width: 240, height: 16),
            font: .systemFont(ofSize: 10, weight: .regular),
            color: secondaryText
        )

        let displayHeader = headerTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "INVOICE" : headerTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        drawText(
            displayHeader,
            in: CGRect(x: pageWidth - margin - 200, y: y, width: 200, height: 30),
            font: .systemFont(ofSize: 26, weight: .bold),
            color: accentColor,
            alignment: .right
        )
        drawText(
            "Invoice #: \(invoiceNo)",
            in: CGRect(x: pageWidth - margin - 220, y: y + 32, width: 220, height: 16),
            font: .systemFont(ofSize: 11, weight: .semibold),
            color: darkText,
            alignment: .right
        )
        drawText(
            "Date: \(DubaiCalendar.formatDate(sale.saleDate))",
            in: CGRect(x: pageWidth - margin - 220, y: y + 48, width: 220, height: 15),
            font: .systemFont(ofSize: 10, weight: .regular),
            color: secondaryText,
            alignment: .right
        )
        if let nextDue = sale.nextPaymentDueDate {
            drawText(
                "Due Date: \(DubaiCalendar.formatDate(nextDue))",
                in: CGRect(x: pageWidth - margin - 220, y: y + 63, width: 220, height: 15),
                font: .systemFont(ofSize: 10, weight: .medium),
                color: sale.isPaymentOverdue() ? NSColor.systemRed : secondaryText,
                alignment: .right
            )
        }

        y += 88
        drawDivider(y: y, x: margin, width: contentWidth, color: borderColor)
        y += 18

        // Bill To + Status Badge
        drawText(
            "BILL TO",
            in: CGRect(x: margin, y: y, width: 150, height: 14),
            font: .systemFont(ofSize: 9.5, weight: .bold),
            color: secondaryText
        )
        drawText(
            "PAYMENT STATUS",
            in: CGRect(x: pageWidth - margin - 180, y: y, width: 180, height: 14),
            font: .systemFont(ofSize: 9.5, weight: .bold),
            color: secondaryText,
            alignment: .right
        )
        y += 18

        let clientName = sale.lead?.name ?? "Customer"
        drawText(
            clientName,
            in: CGRect(x: margin, y: y, width: 320, height: 20),
            font: .systemFont(ofSize: 14, weight: .bold),
            color: darkText
        )

        let statusText = sale.isPaymentOverdue() && sale.paymentStatus != .paid
            ? "\(sale.paymentStatus.rawValue.uppercased()) • OVERDUE"
            : sale.paymentStatus.rawValue.uppercased()
        let statusColor: NSColor = {
            if sale.paymentStatus == .paid { return .systemGreen }
            if sale.isPaymentOverdue() { return .systemRed }
            return .systemOrange
        }()
        drawText(
            statusText,
            in: CGRect(x: pageWidth - margin - 200, y: y, width: 200, height: 20),
            font: .systemFont(ofSize: 12, weight: .bold),
            color: statusColor,
            alignment: .right
        )
        y += 20

        var billLines: [String] = []
        if let company = sale.lead?.company, !company.isEmpty { billLines.append(company) }
        if let phone = sale.lead?.phoneNumber, !phone.isEmpty { billLines.append("Phone: \(phone)") }
        if let email = sale.lead?.email, !email.isEmpty { billLines.append("Email: \(email)") }
        for line in billLines {
            drawText(
                line,
                in: CGRect(x: margin, y: y, width: 340, height: 15),
                font: .systemFont(ofSize: 10.5, weight: .regular),
                color: secondaryText
            )
            y += 16
        }

        y += 18

        // Line Items Table Header
        let tableHeaderRect = CGRect(x: margin, y: y, width: contentWidth, height: 26)
        fillRect(tableHeaderRect, color: accentColor, radius: 4)
        drawText(
            "DESCRIPTION",
            in: CGRect(x: margin + 12, y: y + 7, width: contentWidth - 160, height: 14),
            font: .systemFont(ofSize: 9.5, weight: .bold),
            color: .white
        )
        drawText(
            "AMOUNT (AED)",
            in: CGRect(x: pageWidth - margin - 140, y: y + 7, width: 128, height: 14),
            font: .systemFont(ofSize: 9.5, weight: .bold),
            color: .white,
            alignment: .right
        )
        y += 26

        let descBoxHeight: CGFloat = max(44, measureTextHeight(descriptionText, width: contentWidth - 165, font: .systemFont(ofSize: 11)) + 20)
        let itemRowRect = CGRect(x: margin, y: y, width: contentWidth, height: descBoxHeight)
        fillRect(itemRowRect, color: lightFill, radius: 0)
        drawDivider(y: y + descBoxHeight, x: margin, width: contentWidth, color: borderColor)

        drawText(
            descriptionText,
            in: CGRect(x: margin + 12, y: y + 10, width: contentWidth - 165, height: descBoxHeight - 16),
            font: .systemFont(ofSize: 11, weight: .regular),
            color: darkText
        )
        drawText(
            AEDCurrency.formatFils(sale.totalAmountPaise),
            in: CGRect(x: pageWidth - margin - 140, y: y + 10, width: 128, height: 16),
            font: .systemFont(ofSize: 11, weight: .semibold),
            color: darkText,
            alignment: .right
        )
        y += descBoxHeight + 18

        // Totals Summary Box (Right-aligned)
        let totalsX = pageWidth - margin - 230
        let totalsWidth: CGFloat = 230
        drawSummaryRow(title: "Subtotal / Total", value: AEDCurrency.formatFils(sale.totalAmountPaise), x: totalsX, y: y, width: totalsWidth, titleColor: secondaryText, valueColor: darkText, bold: false)
        y += 20
        drawSummaryRow(title: "Amount Paid", value: AEDCurrency.formatFils(sale.totalPaidPaise), x: totalsX, y: y, width: totalsWidth, titleColor: secondaryText, valueColor: .systemGreen, bold: false)
        y += 22
        drawDivider(y: y, x: totalsX, width: totalsWidth, color: borderColor)
        y += 8
        drawSummaryRow(
            title: "Balance Due",
            value: AEDCurrency.formatFils(sale.remainingBalancePaise),
            x: totalsX,
            y: y,
            width: totalsWidth,
            titleColor: darkText,
            valueColor: sale.remainingBalancePaise > 0 ? .systemOrange : .systemGreen,
            bold: true
        )
        y += 32

        // Payments History (if any)
        let payments = sale.sortedPayments
        if !payments.isEmpty && y < pageHeight - 140 {
            drawText(
                "PAYMENTS RECEIVED",
                in: CGRect(x: margin, y: y, width: 220, height: 15),
                font: .systemFont(ofSize: 10, weight: .bold),
                color: secondaryText
            )
            y += 18
            drawDivider(y: y, x: margin, width: contentWidth, color: borderColor)
            y += 6

            for payment in payments.prefix(8) {
                guard y < pageHeight - 70 else { break }
                let dateStr = DubaiCalendar.formatDate(payment.paymentDate)
                let ref = payment.referenceNumber.isEmpty ? payment.notes : payment.referenceNumber
                let label = ref.isEmpty ? "\(dateStr) • \(payment.method.rawValue)" : "\(dateStr) • \(payment.method.rawValue) (\(ref))"
                drawText(
                    label,
                    in: CGRect(x: margin, y: y, width: contentWidth - 130, height: 16),
                    font: .systemFont(ofSize: 10, weight: .regular),
                    color: darkText
                )
                drawText(
                    AEDCurrency.formatFils(payment.amountPaise),
                    in: CGRect(x: pageWidth - margin - 125, y: y, width: 125, height: 16),
                    font: .systemFont(ofSize: 10, weight: .semibold),
                    color: .systemGreen,
                    alignment: .right
                )
                y += 18
            }
            y += 10
        }

        // Installment Schedule (if any)
        let allocations = sale.installmentAllocations
        if !allocations.isEmpty && y < pageHeight - 120 {
            drawText(
                "INSTALLMENT SCHEDULE",
                in: CGRect(x: margin, y: y, width: 220, height: 15),
                font: .systemFont(ofSize: 10, weight: .bold),
                color: secondaryText
            )
            y += 18
            drawDivider(y: y, x: margin, width: contentWidth, color: borderColor)
            y += 6

            for alloc in allocations.prefix(8) {
                guard y < pageHeight - 70 else { break }
                let status = alloc.isPaid ? "Paid" : "Due \(DubaiCalendar.formatDate(alloc.installment.dueDate))"
                drawText(
                    "Installment #\(alloc.installment.installmentNumber) — \(status)",
                    in: CGRect(x: margin, y: y, width: contentWidth - 130, height: 16),
                    font: .systemFont(ofSize: 10, weight: .regular),
                    color: darkText
                )
                drawText(
                    AEDCurrency.formatFils(alloc.installment.amountPaise),
                    in: CGRect(x: pageWidth - margin - 125, y: y, width: 125, height: 16),
                    font: .systemFont(ofSize: 10, weight: .medium),
                    color: alloc.isPaid ? .systemGreen : darkText,
                    alignment: .right
                )
                y += 18
            }
        }

        // Footer
        let trimmedBank = bankDetails.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedFooter = footerNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        let footerLine = trimmedFooter.isEmpty ? "Thank you for your business — \(displayCompany)" : trimmedFooter

        if !trimmedBank.isEmpty {
            drawText(
                "Payment / Bank Details: \(trimmedBank)",
                in: CGRect(x: margin, y: pageHeight - margin - 52, width: contentWidth, height: 22),
                font: .systemFont(ofSize: 8.5, weight: .regular),
                color: secondaryText,
                alignment: .center
            )
        }
        drawDivider(y: pageHeight - margin - 26, x: margin, width: contentWidth, color: borderColor)
        drawText(
            footerLine,
            in: CGRect(x: margin, y: pageHeight - margin - 18, width: contentWidth, height: 15),
            font: .systemFont(ofSize: 9.5, weight: .regular),
            color: secondaryText,
            alignment: .center
        )

        NSGraphicsContext.restoreGraphicsState()
        cgContext.endPDFPage()
        cgContext.closePDF()

        return pdfData as Data
    }

    // MARK: - CoreGraphics / AppKit Helpers

    private static func drawText(
        _ string: String,
        in rect: CGRect,
        font: NSFont,
        color: NSColor,
        alignment: NSTextAlignment = .left
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byWordWrapping
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        NSAttributedString(string: string, attributes: attrs).draw(in: rect)
    }

    private static func measureTextHeight(_ string: String, width: CGFloat, font: NSFont) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let rect = NSString(string: string).boundingRect(
            with: CGSize(width: width, height: 300),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs
        )
        return ceil(rect.height)
    }

    private static func drawDivider(y: CGFloat, x: CGFloat, width: CGFloat, color: NSColor) {
        color.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 0.75
        path.move(to: CGPoint(x: x, y: y))
        path.line(to: CGPoint(x: x + width, y: y))
        path.stroke()
    }

    private static func fillRect(_ rect: CGRect, color: NSColor, radius: CGFloat) {
        color.setFill()
        if radius > 0 {
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        } else {
            NSBezierPath.fill(rect)
        }
    }

    private static func drawSummaryRow(
        title: String,
        value: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        titleColor: NSColor,
        valueColor: NSColor,
        bold: Bool
    ) {
        let fontSize: CGFloat = bold ? 12.5 : 10.5
        drawText(
            title,
            in: CGRect(x: x, y: y, width: width * 0.52, height: 18),
            font: .systemFont(ofSize: fontSize, weight: bold ? .bold : .regular),
            color: titleColor
        )
        drawText(
            value,
            in: CGRect(x: x + width * 0.45, y: y, width: width * 0.55, height: 18),
            font: .systemFont(ofSize: fontSize, weight: bold ? .bold : .semibold),
            color: valueColor,
            alignment: .right
        )
    }
}
