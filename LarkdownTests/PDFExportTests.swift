import AppKit
import Foundation
import PDFKit
import Testing
@testable import Larkdown

@Suite(.serialized)
struct PDFExportTests {
    // A 1x1 PNG.
    private let tinyPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!

    @MainActor
    @Test func exportsPaginatedLightModePDFWithRenderedMarkdownAndLocalImage() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let imageURL = directory.appendingPathComponent("diagram.png")
        try tinyPNG.write(to: imageURL)

        let documentURL = directory.appendingPathComponent("report.md")
        let outputURL = directory.appendingPathComponent("report.pdf")

        let repeatedSections = (1...35).map { index in
            """
            ## Section \(index)

            Paragraph \(index) with **bold text**, `inlineCode`, and explanatory prose that fills enough vertical space across multiple pages when paginated for export.
            """
        }.joined(separator: "\n\n")

        let source = """
        # Export Title

        | Column A | Column B |
        | --- | --- |
        | Cell Alpha | Cell Beta |

        ```swift
        let exportedToken = "Hello PDF"
        ```

        ![Local Diagram](diagram.png)

        \(repeatedSections)
        """

        let printInfo = NSPrintInfo()
        printInfo.paperSize = NSSize(width: 612, height: 792)

        let exporter = MarkdownPDFExporter()
        try await exporter.exportPDF(
            source: source,
            documentURL: documentURL,
            printInfo: printInfo,
            to: outputURL,
            hostWindow: nil
        )

        let pdf = try #require(PDFDocument(url: outputURL))
        #expect(pdf.pageCount >= 2)

        let firstPage = try #require(pdf.page(at: 0))
        let bounds = firstPage.bounds(for: .mediaBox)
        #expect(abs(bounds.width - printInfo.paperSize.width) < 1)
        #expect(abs(bounds.height - printInfo.paperSize.height) < 1)

        let extractedText = pdf.string ?? ""
        #expect(extractedText.contains("Export Title"))
        #expect(extractedText.contains("Cell Alpha"))
        #expect(extractedText.contains("exportedToken"))
        #expect(extractedText.contains("Section 35"))
    }

    @MainActor
    @Test func defaultPDFFileNameUsesDocumentURLOrDisplayName() {
        let savedURL = URL(fileURLWithPath: "/tmp/Quarterly Notes.markdown")
        #expect(MarkdownPDFExporter.defaultPDFFileName(for: savedURL, displayName: "Quarterly Notes.markdown") == "Quarterly Notes.pdf")

        #expect(MarkdownPDFExporter.defaultPDFFileName(for: nil, displayName: "Untitled") == "Untitled.pdf")
        #expect(MarkdownPDFExporter.defaultPDFFileName(for: nil, displayName: "Draft.md") == "Draft.pdf")
    }

    @MainActor
    @Test func fileMenuContainsExportAsPDFAndPrintAndDocumentValidatesThem() throws {
        let menu = MainMenuFactory.make()
        let fileMenu = try #require(menu.item(withTitle: "File")?.submenu)
        let exportItem = try #require(fileMenu.item(withTitle: "Export as PDF…"))
        let printItem = try #require(fileMenu.item(withTitle: "Print…"))

        #expect(exportItem.action == #selector(LarkdownDocument.exportAsPDF(_:)))
        #expect(exportItem.keyEquivalent == "E")
        #expect(printItem.action == #selector(NSDocument.printDocument(_:)))
        #expect(printItem.keyEquivalent == "p")

        let document = LarkdownDocument()
        #expect(document.validateMenuItem(exportItem))
        #expect(document.validateMenuItem(printItem))

        document.close()
        #expect(!document.validateMenuItem(exportItem))
        #expect(!document.validateMenuItem(printItem))
    }
}
