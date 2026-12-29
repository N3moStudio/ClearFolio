import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers
import VisionKit

/// Native Apple PDF scanner home screen using VisionKit (VNDocumentCameraViewController) and PDFKit.
final class ScannerHomeViewController: UITableViewController {
    private let documentStore: ScanDocumentStore
    private var items: [ScanDocumentItem] = []

    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private lazy var emptyStateView: UIView = {
        let container = UIView()
        let stack = UIStackView()
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(systemName: "doc.viewfinder"))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 54, weight: .light)

        let title = UILabel()
        title.text = "No Scans Yet"
        title.font = .preferredFont(forTextStyle: .title3)
        title.textColor = .label

        let subtitle = UILabel()
        subtitle.text = "Scan paper documents or import PDFs to keep them organized locally."
        subtitle.font = .preferredFont(forTextStyle: .subheadline)
        subtitle.textColor = .secondaryLabel
        subtitle.textAlignment = .center
        subtitle.numberOfLines = 0

        var buttonConfig = UIButton.Configuration.filled()
        buttonConfig.title = "Scan Document"
        buttonConfig.image = UIImage(systemName: "camera.fill")
        buttonConfig.imagePadding = 8
        buttonConfig.cornerStyle = .medium

        let scanButton = UIButton(configuration: buttonConfig, primaryAction: UIAction { [weak self] _ in
            self?.startDocumentScan()
        })

        stack.addArrangedSubview(icon)
        stack.addArrangedSubview(title)
        stack.addArrangedSubview(subtitle)
        stack.addArrangedSubview(scanButton)
        stack.setCustomSpacing(20, after: subtitle)

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: container.centerYAnchor, constant: -32),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -32)
        ])
        return container
    }()

    init(documentStore: ScanDocumentStore) {
        self.documentStore = documentStore
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "ClearFolio"
        view.backgroundColor = .systemGroupedBackground

        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "ScanCell")
        tableView.rowHeight = 76

        let settingsItem = UIBarButtonItem(
            image: UIImage(systemName: "gearshape"),
            style: .plain,
            target: self,
            action: #selector(openSettings)
        )
        let scanItem = UIBarButtonItem(
            image: UIImage(systemName: "doc.viewfinder"),
            style: .plain,
            target: self,
            action: #selector(startDocumentScan)
        )
        let importItem = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.down"),
            style: .plain,
            target: self,
            action: #selector(importPDF)
        )

        navigationItem.leftBarButtonItem = settingsItem
        navigationItem.rightBarButtonItems = [scanItem, importItem]

        reloadDocuments()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadDocuments()
    }

    private func reloadDocuments() {
        items = documentStore.loadAll()
        tableView.backgroundView = items.isEmpty ? emptyStateView : nil
        tableView.reloadData()
    }

    @objc private func openSettings() {
        let settingsVC = SettingsViewController(documentStore: documentStore)
        navigationController?.pushViewController(settingsVC, animated: true)
    }

    @objc private func startDocumentScan() {
        guard VNDocumentCameraViewController.isSupported else {
            let alert = UIAlertController(
                title: "Scanner Unavailable",
                message: "Document camera scanning requires a supported iPhone or iPad camera. You can still import PDFs using the Import button.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "Import PDF", style: .default) { [weak self] _ in
                self?.importPDF()
            })
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
            present(alert, animated: true)
            return
        }

        let scanner = VNDocumentCameraViewController()
        scanner.delegate = self
        present(scanner, animated: true)
    }

    @objc private func importPDF() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf, .image], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        present(picker, animated: true)
    }

    // MARK: - UITableViewDataSource & Delegate

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ScanCell", for: indexPath)
        let item = items[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = item.title
        let pageLabel = item.pageCount == 1 ? "1 page" : "\(item.pageCount) pages"
        let sizeLabel = ByteCountFormatter.string(fromByteCount: item.byteSize, countStyle: .file)
        content.secondaryText = "\(pageLabel) • \(sizeLabel) • \(dateFormatter.string(from: item.createdAt))"
        content.secondaryTextProperties.color = .secondaryLabel
        content.image = makeThumbnail(for: item) ?? UIImage(systemName: "doc.fill")
        content.imageProperties.maximumSize = CGSize(width: 44, height: 56)
        content.imageProperties.cornerRadius = 4
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        let viewer = PDFViewerViewController(item: item, documentStore: documentStore)
        navigationController?.pushViewController(viewer, animated: true)
    }

    override func tableView(
        _ tableView: UITableView,
        commit editingStyle: UITableViewCell.EditingStyle,
        forRowAt indexPath: IndexPath
    ) {
        guard editingStyle == .delete else { return }
        let item = items[indexPath.row]
        try? documentStore.delete(id: item.id)
        reloadDocuments()
    }

    private func makeThumbnail(for item: ScanDocumentItem) -> UIImage? {
        let url = documentStore.fileURL(for: item)
        guard let doc = PDFDocument(url: url), let page = doc.page(at: 0) else {
            return nil
        }
        return page.thumbnail(of: CGSize(width: 88, height: 112), for: .mediaBox)
    }

    private func saveScannedDocument(_ scan: VNDocumentCameraScan) {
        let pdfDocument = PDFDocument()
        for index in 0..<scan.pageCount {
            let image = scan.imageOfPage(at: index)
            if let page = PDFPage(image: image) {
                pdfDocument.insert(page, at: pdfDocument.pageCount)
            }
        }
        guard let data = pdfDocument.dataRepresentation(), pdfDocument.pageCount > 0 else {
            return
        }
        let defaultTitle = scan.title.isEmpty ? "Scan \(defaultTimestampTitle())" : scan.title
        try? documentStore.savePDF(data: data, title: defaultTitle, pageCount: pdfDocument.pageCount)
        reloadDocuments()
    }

    private func defaultTimestampTitle() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, h:mm a"
        return formatter.string(from: Date())
    }
}

extension ScannerHomeViewController: VNDocumentCameraViewControllerDelegate {
    func documentCameraViewController(
        _ controller: VNDocumentCameraViewController,
        didFinishWith scan: VNDocumentCameraScan
    ) {
        controller.dismiss(animated: true) { [weak self] in
            self?.saveScannedDocument(scan)
        }
    }

    func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
        controller.dismiss(animated: true)
    }

    func documentCameraViewController(
        _ controller: VNDocumentCameraViewController,
        didFailWithError error: Error
    ) {
        controller.dismiss(animated: true) { [weak self] in
            let alert = UIAlertController(
                title: "Scan Failed",
                message: error.localizedDescription,
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            self?.present(alert, animated: true)
        }
    }
}

extension ScannerHomeViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let title = url.deletingPathExtension().lastPathComponent

        if let pdf = PDFDocument(url: url), let data = pdf.dataRepresentation() {
            try? documentStore.savePDF(data: data, title: title, pageCount: max(1, pdf.pageCount))
            reloadDocuments()
            return
        }

        if let image = UIImage(contentsOfFile: url.path), let page = PDFPage(image: image) {
            let doc = PDFDocument()
            doc.insert(page, at: 0)
            if let data = doc.dataRepresentation() {
                try? documentStore.savePDF(data: data, title: title, pageCount: 1)
                reloadDocuments()
            }
        }
    }
}

/// Native PDFKit viewer with share and rename actions.
final class PDFViewerViewController: UIViewController {
    private var item: ScanDocumentItem
    private let documentStore: ScanDocumentStore
    private let pdfView = PDFView()

    init(item: ScanDocumentItem, documentStore: ScanDocumentStore) {
        self.item = item
        self.documentStore = documentStore
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = item.title
        view.backgroundColor = .systemBackground

        pdfView.translatesAutoresizingMaskIntoConstraints = false
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.document = PDFDocument(url: documentStore.fileURL(for: item))

        view.addSubview(pdfView)
        NSLayoutConstraint.activate([
            pdfView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            pdfView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pdfView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        let shareItem = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"),
            style: .plain,
            target: self,
            action: #selector(sharePDF)
        )
        let renameItem = UIBarButtonItem(
            image: UIImage(systemName: "pencil"),
            style: .plain,
            target: self,
            action: #selector(renamePDF)
        )
        navigationItem.rightBarButtonItems = [shareItem, renameItem]
    }

    @objc private func sharePDF() {
        let url = documentStore.fileURL(for: item)
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.barButtonItem = navigationItem.rightBarButtonItems?.first
        }
        present(activity, animated: true)
    }

    @objc private func renamePDF() {
        let alert = UIAlertController(title: "Rename Document", message: nil, preferredStyle: .alert)
        alert.addTextField { [weak self] field in
            field.text = self?.item.title
            field.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self] _ in
            guard let self, let text = alert.textFields?.first?.text else { return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            try? self.documentStore.rename(id: self.item.id, to: trimmed)
            self.item.title = trimmed
            self.title = trimmed
        })
        present(alert, animated: true)
    }
}
