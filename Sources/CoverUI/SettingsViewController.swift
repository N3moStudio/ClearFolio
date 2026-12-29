import UIKit

/// Intentionally ordinary PDF scanner Settings screen with no visible cover/unlock hints.
final class SettingsViewController: UITableViewController {
    private let documentStore: ScanDocumentStore

    private enum Section: Int, CaseIterable {
        case storage
        case privacy
        case about
    }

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
        title = "Settings"
        view.backgroundColor = .systemGroupedBackground
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "SettingsCell")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section) {
        case .storage: return "Storage"
        case .privacy: return "Scanner"
        case .about: return "General"
        case .none: return nil
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .storage: return 2
        case .privacy: return 1
        case .about: return 1
        case .none: return 0
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "SettingsCell", for: indexPath)
        var content = cell.defaultContentConfiguration()
        cell.accessoryType = .none

        switch Section(rawValue: indexPath.section) {
        case .storage:
            if indexPath.row == 0 {
                let count = documentStore.loadAll().count
                let totalBytes = ByteCountFormatter.string(fromByteCount: documentStore.totalByteSize(), countStyle: .file)
                content.text = "Saved Documents"
                content.secondaryText = "\(count) • \(totalBytes)"
                content.image = UIImage(systemName: "folder")
                cell.selectionStyle = .none
            } else {
                content.text = "Clear All Scans"
                content.textProperties.color = .systemRed
                content.image = UIImage(systemName: "trash")
                content.imageProperties.tintColor = .systemRed
                cell.selectionStyle = .default
            }
        case .privacy:
            content.text = "On-Device Processing"
            content.secondaryText = "Apple VisionKit"
            content.image = UIImage(systemName: "doc.text.viewfinder")
            cell.selectionStyle = .none
        case .about:
            content.text = "About ClearFolio"
            content.image = UIImage(systemName: "info.circle")
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        case .none:
            break
        }

        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        switch Section(rawValue: indexPath.section) {
        case .storage where indexPath.row == 1:
            confirmClearAllScans()
        case .about:
            let aboutVC = AboutViewController()
            navigationController?.pushViewController(aboutVC, animated: true)
        default:
            break
        }
    }

    private func confirmClearAllScans() {
        let alert = UIAlertController(
            title: "Clear All Scans?",
            message: "This permanently removes all saved PDFs from ClearFolio.",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete All", style: .destructive) { [weak self] _ in
            try? self?.documentStore.clearAll()
            self?.tableView.reloadData()
        })
        present(alert, animated: true)
    }
}
