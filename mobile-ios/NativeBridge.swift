import Capacitor
import PDFKit
import QuickLook
import UIKit
import UniformTypeIdentifiers
import VisionKit

class UniversityNotesViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(UniversityFilesPlugin())
        bridge?.registerPluginInstance(PDFLibraryPlugin())
    }
}

private enum FileIssue: Error {
    case invalid, limit, busy
}

private let backupLimit = 8 * 1024 * 1024
private let notePDFLimit = 64 * 1024 * 1024
private let libraryFileLimit = 128 * 1024 * 1024

private func localized(_ call: CAPPluginCall, _ ps: String, _ dr: String, _ en: String) -> String {
    switch call.getString("language") {
    case "ps": return ps
    case "dr": return dr
    default: return en
    }
}

private func safeName(_ name: String?, ext: String, fallback: String) -> String {
    let stem = ((name ?? fallback) as NSString).deletingPathExtension
    let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))
    let clean = stem.components(separatedBy: forbidden).joined(separator: "_")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return (clean.isEmpty ? fallback : String(clean.prefix(55))) + "." + ext
}

private func temporaryFolder() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    return directory
}

private func readSize(_ url: URL) throws -> Int {
    let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard attributes.isRegularFile == true, let size = attributes.fileSize else { throw FileIssue.invalid }
    return size
}

private final class DocumentPicker: NSObject, UIDocumentPickerDelegate {
    private var completion: ((URL?) -> Void)?

    func show(_ picker: UIDocumentPickerViewController, on controller: UIViewController?,
              completion: @escaping (URL?) -> Void) throws {
        guard self.completion == nil, let controller, controller.presentedViewController == nil else {
            throw FileIssue.busy
        }
        self.completion = completion
        picker.delegate = self
        picker.modalPresentationStyle = .fullScreen
        controller.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finish(urls.first)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finish(nil)
    }

    private func finish(_ url: URL?) {
        let callback = completion
        completion = nil
        callback?(url)
    }
}

private final class FilePreview: QLPreviewController, QLPreviewControllerDataSource {
    private let url: URL

    init(url: URL) {
        self.url = url
        super.init(nibName: nil, bundle: nil)
        dataSource = self
    }

    required init?(coder: NSCoder) { return nil }
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        url as NSURL
    }
}

@objc(UniversityFilesPlugin)
final class UniversityFilesPlugin: CAPPlugin, CAPBridgedPlugin {
    let identifier = "UniversityFilesPlugin"
    let jsName = "UniversityNative"
    let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "openExternal", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "saveBackup", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openBackup", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "getPdfCapabilities", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "beginPdf", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "appendPdf", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "finishPdf", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "cancelPdf", returnType: CAPPluginReturnPromise)
    ]

    private struct PDFTransfer {
        let id: String
        let url: URL
        let handle: FileHandle
        let size: Int
        var written = 0
        var index = 0
    }

    private var transfer: PDFTransfer?
    private let picker = DocumentPicker()

    @objc func openExternal(_ call: CAPPluginCall) {
        guard let value = call.getString("url"), let url = URL(string: value),
              url.scheme == "https", url.host != nil else {
            call.reject("Invalid external link")
            return
        }
        DispatchQueue.main.async {
            UIApplication.shared.open(url) { opened in
                if opened { call.resolve() } else { call.reject("Unable to open link") }
            }
        }
    }

    @objc func saveBackup(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard let bytes = call.getString("data")?.data(using: .utf8),
                  bytes.count <= backupLimit else { call.reject("Invalid backup"); return }
            var directory: URL?
            do {
                let folder = try temporaryFolder()
                directory = folder
                let file = folder.appendingPathComponent(safeName(call.getString("fileName"), ext: "json",
                                                                 fallback: "University-Notes-Backup"))
                try bytes.write(to: file, options: .atomic)
                try self.export(file, call: call)
            } catch {
                if let directory { try? FileManager.default.removeItem(at: directory) }
                call.reject("Unable to save backup", nil, error)
            }
        }
    }

    @objc func openBackup(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                try self.picker.show(UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true),
                                     on: self.bridge?.viewController) { url in
                    guard let url else { call.resolve(["cancelled": true]); return }
                    do {
                        guard try readSize(url) <= backupLimit else { throw FileIssue.limit }
                        let data = try Data(contentsOf: url)
                        guard data.count <= backupLimit, let text = String(data: data, encoding: .utf8) else {
                            throw FileIssue.invalid
                        }
                        call.resolve(["data": text])
                    } catch { call.reject("Unable to read backup", nil, error) }
                }
            } catch { call.reject("Unable to open file picker", nil, error) }
        }
    }

    @objc func getPdfCapabilities(_ call: CAPPluginCall) {
        call.resolve(["chunked": 1])
    }

    @objc func beginPdf(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard self.transfer == nil, let size = call.getInt("size"), (1...notePDFLimit).contains(size) else {
                call.reject("Invalid PDF transfer")
                return
            }
            var directory: URL?
            do {
                let folder = try temporaryFolder()
                directory = folder
                let url = folder.appendingPathComponent(safeName(call.getString("fileName"), ext: "pdf",
                                                                fallback: "University-Notes"))
                try Data().write(to: url)
                let id = UUID().uuidString
                self.transfer = try PDFTransfer(id: id, url: url, handle: FileHandle(forWritingTo: url), size: size)
                call.resolve(["id": id])
            } catch {
                if let directory { try? FileManager.default.removeItem(at: directory) }
                call.reject("Unable to start PDF export", nil, error)
            }
        }
    }

    @objc func appendPdf(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard var transfer = self.transfer, transfer.id == call.getString("id"),
                  transfer.index == call.getInt("index"), let data = call.getString("data"),
                  data.utf8.count <= 131_072, let bytes = Data(base64Encoded: data),
                  !bytes.isEmpty, bytes.count <= transfer.size - transfer.written else {
                call.reject("Invalid PDF chunk")
                return
            }
            do {
                try transfer.handle.write(contentsOf: bytes)
                transfer.written += bytes.count
                transfer.index += 1
                self.transfer = transfer
                call.resolve()
            } catch { call.reject("Unable to write PDF", nil, error) }
        }
    }

    @objc func finishPdf(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard let transfer = self.transfer, transfer.id == call.getString("id"),
                  transfer.written == transfer.size else { call.reject("Incomplete PDF"); return }
            self.transfer = nil
            do {
                try transfer.handle.close()
                try self.export(transfer.url, call: call)
            } catch {
                try? FileManager.default.removeItem(at: transfer.url.deletingLastPathComponent())
                call.reject("Unable to save PDF", nil, error)
            }
        }
    }

    @objc func cancelPdf(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            if let transfer = self.transfer, transfer.id == call.getString("id") {
                self.transfer = nil
                try? transfer.handle.close()
                try? FileManager.default.removeItem(at: transfer.url.deletingLastPathComponent())
            }
            call.resolve()
        }
    }

    private func export(_ file: URL, call: CAPPluginCall) throws {
        try picker.show(UIDocumentPickerViewController(forExporting: [file], asCopy: true),
                        on: bridge?.viewController) { url in
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
            call.resolve(["cancelled": url == nil])
        }
    }
}

@objc(PDFLibraryPlugin)
final class PDFLibraryPlugin: CAPPlugin, CAPBridgedPlugin, VNDocumentCameraViewControllerDelegate {
    let identifier = "PDFLibraryPlugin"
    let jsName = "PdfLibrary"
    let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "getCapabilities", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "list", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pick", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "open", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "scan", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "share", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "export", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "remove", returnType: CAPPluginReturnPromise)
    ]

    private struct Entry {
        let id: String
        let url: URL
        let size: Int
        let kind: String

        var data: [String: Any] { ["id": id, "name": url.lastPathComponent, "size": size, "kind": kind] }
    }

    private let files = FileManager.default
    private let picker = DocumentPicker()
    private var scanCall: CAPPluginCall?

    @objc func getCapabilities(_ call: CAPPluginCall) {
        call.resolve(["available": true, "namedScans": true])
    }

    private func library() throws -> URL {
        let container = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                      appropriateFor: nil, create: true)
        let root = container.appendingPathComponent("UniversityNotesPDFs", isDirectory: true)
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func entry(in directory: URL) throws -> Entry {
        let id = directory.lastPathComponent
        let parts = id.split(separator: "_")
        guard parts.count == 2, UUID(uuidString: String(parts[1])) != nil,
              ["scan", "import"].contains(String(parts[0])) else { throw FileIssue.invalid }
        guard let url = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension.lowercased() == "pdf" }) else { throw FileIssue.invalid }
        return try Entry(id: id, url: url, size: readSize(url), kind: String(parts[0]))
    }

    private func listEntries() throws -> [Entry] {
        try files.contentsOfDirectory(at: library(), includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .compactMap { try? entry(in: $0) }
    }

    private func resolveEntry(_ call: CAPPluginCall) throws -> Entry {
        guard let id = call.getString("id"), let document = try listEntries().first(where: { $0.id == id }) else {
            throw FileIssue.invalid
        }
        return document
    }

    private func store(_ input: URL, name: String, kind: String) throws -> Entry {
        let size = try readSize(input)
        let documents = try listEntries()
        let maxTotal = 512 * 1024 * 1024
        guard size > 0, size <= libraryFileLimit, documents.count < 100,
              size <= maxTotal - documents.reduce(0, { $0 + $1.size }) else { throw FileIssue.limit }
        guard PDFDocument(url: input) != nil else { throw FileIssue.invalid }
        let root = try library()
        let scratch = root.appendingPathComponent("." + UUID().uuidString, isDirectory: true)
        let destination = root.appendingPathComponent(kind + "_" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: scratch) }
        try files.copyItem(at: input, to: scratch.appendingPathComponent(name))
        try files.moveItem(at: scratch, to: destination)
        return Entry(id: destination.lastPathComponent, url: destination.appendingPathComponent(name), size: size, kind: kind)
    }

    @objc func list(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                let entries = try self.listEntries().sorted {
                    $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
                }
                call.resolve(["items": entries.map { $0.data }, "folders": []])
            } catch { call.reject("Unable to list PDFs", nil, error) }
        }
    }

    @objc func pick(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                try self.picker.show(UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true),
                                     on: self.bridge?.viewController) { url in
                    guard let url else { call.resolve(["cancelled": true]); return }
                    let name = safeName(url.lastPathComponent, ext: "pdf", fallback: "Document")
                    do {
                        let document = try self.store(url, name: name, kind: "import")
                        call.resolve(["document": document.data])
                    } catch FileIssue.limit { call.reject("PDF library limit reached", "LIMIT") }
                    catch { call.reject("Unable to import PDF", nil, error) }
                }
            } catch { call.reject("Unable to open Files", nil, error) }
        }
    }

    @objc func open(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                let document = try self.resolveEntry(call)
                guard let controller = self.bridge?.viewController else { throw FileIssue.busy }
                // The previous picker may still be dismissing after an import.
                let display = {
                    guard controller.presentedViewController == nil else {
                        call.reject("Another window is open")
                        return
                    }
                    controller.present(FilePreview(url: document.url), animated: true) { call.resolve() }
                }
                if let presented = controller.presentedViewController, presented.isBeingDismissed,
                   let transition = presented.transitionCoordinator {
                    if !transition.animate(alongsideTransition: nil, completion: { _ in display() }) { display() }
                } else if controller.presentedViewController is UIDocumentPickerViewController {
                    controller.dismiss(animated: true, completion: display)
                } else { display() }
            } catch { call.reject("Unable to open PDF", nil, error) }
        }
    }

    @objc func export(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                let document = try self.resolveEntry(call)
                try self.picker.show(UIDocumentPickerViewController(forExporting: [document.url], asCopy: true),
                                     on: self.bridge?.viewController) { url in call.resolve(["cancelled": url == nil]) }
            } catch { call.reject("Unable to save PDF", nil, error) }
        }
    }

    @objc func share(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                let document = try self.resolveEntry(call)
                guard let controller = self.bridge?.viewController, controller.presentedViewController == nil else {
                    throw FileIssue.busy
                }
                let activity = UIActivityViewController(activityItems: [document.url], applicationActivities: nil)
                activity.popoverPresentationController?.sourceView = controller.view
                activity.popoverPresentationController?.sourceRect = CGRect(x: controller.view.bounds.midX,
                                                                           y: controller.view.bounds.midY, width: 1, height: 1)
                activity.completionWithItemsHandler = { _, completed, _, error in
                    if let error { call.reject("Unable to share PDF", nil, error) }
                    else { call.resolve(["cancelled": !completed]) }
                }
                controller.present(activity, animated: true)
            } catch { call.reject("Unable to share PDF", nil, error) }
        }
    }

    @objc func remove(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            do {
                let document = try self.resolveEntry(call)
                try self.files.removeItem(at: document.url.deletingLastPathComponent())
                call.resolve()
            } catch { call.reject("Unable to remove PDF", nil, error) }
        }
    }

    @objc func scan(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard VNDocumentCameraViewController.isSupported, self.scanCall == nil,
                  let controller = self.bridge?.viewController, controller.presentedViewController == nil else {
                call.reject("Scanner unavailable")
                return
            }
            self.scanCall = call
            let scanner = VNDocumentCameraViewController()
            scanner.delegate = self
            scanner.modalPresentationStyle = .fullScreen
            controller.present(scanner, animated: true)
        }
    }

    func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
        let call = scanCall
        scanCall = nil
        controller.dismiss(animated: true) { call?.resolve(["cancelled": true]) }
    }

    func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
        let call = scanCall
        scanCall = nil
        controller.dismiss(animated: true) { call?.reject("Scanner failed", nil, error) }
    }

    func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
        guard let call = scanCall else { controller.dismiss(animated: true); return }
        scanCall = nil
        controller.dismiss(animated: true) {
            guard scan.pageCount > 0 else { call.reject("No scanned pages", "SCAN_EMPTY"); return }
            guard scan.pageCount <= 50 else { call.reject("Too many pages", "LIMIT"); return }
            self.nameScan(scan, call: call)
        }
    }

    private func nameScan(_ scan: VNDocumentCameraScan, call: CAPPluginCall) {
        guard let controller = bridge?.viewController, controller.presentedViewController == nil else {
            call.reject("Unable to save scan", "SCAN_SAVE")
            return
        }
        let alert = UIAlertController(title: localized(call, "د سکن نوم", "نام اسکن", "Scan name"),
                                      message: nil, preferredStyle: .alert)
        let defaultName = localized(call, "سکن", "اسکن", "Scan")
        alert.addTextField { $0.text = defaultName + " " + Date.now.formatted(.iso8601.year().month().day()) }
        alert.addAction(UIAlertAction(title: localized(call, "لغوه", "لغو", "Cancel"), style: .cancel) { _ in
            call.resolve(["cancelled": true])
        })
        alert.addAction(UIAlertAction(title: localized(call, "خوندي کول", "ذخیره", "Save"), style: .default) { [weak alert] _ in
            let name = safeName((alert?.textFields?.first?.text ?? defaultName) + ".pdf", ext: "pdf", fallback: defaultName)
            do {
                let directory = try temporaryFolder()
                defer { try? self.files.removeItem(at: directory) }
                let url = directory.appendingPathComponent(name)
                let page = CGRect(x: 0, y: 0, width: 595, height: 842)
                try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { context in
                    for index in 0..<scan.pageCount {
                        autoreleasepool {
                            let image = scan.imageOfPage(at: index)
                            let scale = min(page.width / image.size.width, page.height / image.size.height)
                            let width = image.size.width * scale
                            let height = image.size.height * scale
                            context.beginPage()
                            image.draw(in: CGRect(x: (page.width - width) / 2, y: (page.height - height) / 2,
                                                  width: width, height: height))
                        }
                    }
                }
                let document = try self.store(url, name: name, kind: "scan")
                call.resolve(["document": document.data])
            } catch FileIssue.limit { call.reject("PDF library limit reached", "LIMIT") }
            catch { call.reject("Unable to save scan", "SCAN_SAVE", error) }
        })
        controller.present(alert, animated: true)
    }
}
