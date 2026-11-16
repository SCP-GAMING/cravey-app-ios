import Foundation

/// A PDF brought into a job from the phone, such as the builder's original work order. It is
/// copied into the job's PDFs folder as it is, so it travels in the job zip with everything
/// else. The rules match the Android app's AddedPdf.
public enum AddedPdf {
    /// The endings the app's own PDFs use. Each of those is saved over every time it is made again.
    private static let madeHere = ["_WorkOrder", "_Rewrite", "_Checklist", "_Materials", "_Signatures", "_Equipment", "_HVACSummary", "_ServiceSummary"]

    /// The name the copy gets. It always ends in .pdf. A name the app would save over later
    /// (for example "72123_WorkOrder.pdf") gets "_original" added, so the added paper is never
    /// replaced by one the app makes.
    public static func fileName(_ displayName: String?) -> String {
        let raw = (displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let named = raw.lowercased().hasSuffix(".pdf") ? String(raw.dropLast(4)) : raw
        let stem = WorkOrderNames.safeFileName(named, fallback: "Added")
        let clash = madeHere.contains { stem.lowercased().hasSuffix($0.lowercased()) }
        return (clash ? stem + "_original" : stem) + ".pdf"
    }

    /// True when the first bytes of a file say it is a PDF. A few programs put a little junk before the marker.
    public static func looksLikePdf(_ head: Data) -> Bool {
        let marker = Data("%PDF-".utf8)
        return head.prefix(1024).range(of: marker) != nil
    }

    public static func summary(saved: Int, notPdf: Int, failed: Int) -> String {
        var parts: [String] = []
        if saved > 0 { parts.append(saved == 1 ? "PDF added to this job." : "\(saved) PDFs added to this job.") }
        if notPdf > 0 {
            parts.append(notPdf == 1 ? "1 file wasn't a PDF and was left out." : "\(notPdf) files weren't PDFs and were left out.")
        }
        if failed > 0 { parts.append(failed == 1 ? "1 PDF couldn't be copied." : "\(failed) PDFs couldn't be copied.") }
        return parts.isEmpty ? "No PDF was added." : parts.joined(separator: " ")
    }
}
