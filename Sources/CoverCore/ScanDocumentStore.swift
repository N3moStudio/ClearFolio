import Foundation

public struct ScanDocumentItem: Codable, Equatable, Identifiable {
    public let id: UUID
    public var title: String
    public let filename: String
    public let pageCount: Int
    public let byteSize: Int64
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        filename: String,
        pageCount: Int,
        byteSize: Int64,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.filename = filename
        self.pageCount = max(1, pageCount)
        self.byteSize = max(0, byteSize)
        self.createdAt = createdAt
    }
}

/// Manages local PDF scans inside an isolated subdirectory so nothing collides with the host app.
public final class ScanDocumentStore {
    public let baseDirectory: URL
    private let metadataURL: URL
    private let fileManager: FileManager

    public init(
        baseDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.baseDirectory = docs.appendingPathComponent("ClearFolioScans", isDirectory: true)
        }
        self.metadataURL = self.baseDirectory.appendingPathComponent("index.json")
        ensureDirectoryExists()
    }

    public func ensureDirectoryExists() {
        try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
    }

    public func loadAll() -> [ScanDocumentItem] {
        guard let data = try? Data(contentsOf: metadataURL),
              let items = try? JSONDecoder().decode([ScanDocumentItem].self, from: data) else {
            return []
        }
        return items.sorted { $0.createdAt > $1.createdAt }
    }

    public func fileURL(for item: ScanDocumentItem) -> URL {
        baseDirectory.appendingPathComponent(item.filename)
    }

    @discardableResult
    public func savePDF(data: Data, title: String, pageCount: Int, createdAt: Date = Date()) throws -> ScanDocumentItem {
        ensureDirectoryExists()
        let id = UUID()
        let filename = "\(id.uuidString).pdf"
        let destination = baseDirectory.appendingPathComponent(filename)
        try data.write(to: destination, options: .atomic)

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = ScanDocumentItem(
            id: id,
            title: cleanTitle.isEmpty ? "Scanned Document" : cleanTitle,
            filename: filename,
            pageCount: pageCount,
            byteSize: Int64(data.count),
            createdAt: createdAt
        )

        var items = loadAll()
        items.insert(item, at: 0)
        try persist(items)
        return item
    }

    public func rename(id: UUID, to newTitle: String) throws {
        let cleanTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        var items = loadAll()
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].title = cleanTitle
        try persist(items)
    }

    public func delete(id: UUID) throws {
        var items = loadAll()
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let removed = items.remove(at: index)
        let file = fileURL(for: removed)
        try? fileManager.removeItem(at: file)
        try persist(items)
    }

    public func clearAll() throws {
        let items = loadAll()
        for item in items {
            try? fileManager.removeItem(at: fileURL(for: item))
        }
        try persist([])
    }

    public func totalByteSize() -> Int64 {
        loadAll().reduce(0) { $0 + $1.byteSize }
    }

    private func persist(_ items: [ScanDocumentItem]) throws {
        ensureDirectoryExists()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(items)
        try data.write(to: metadataURL, options: .atomic)
    }
}
