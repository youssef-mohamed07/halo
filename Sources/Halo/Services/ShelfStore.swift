import AppKit
import UniformTypeIdentifiers

/// Files dropped on the notch. Kept by path, so they stay where they are on disk.
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [URL] = []
    /// Files currently being converted.
    @Published private(set) var working: Set<URL> = []
    private let key = "halo.shelf"

    init() {
        items = (UserDefaults.standard.stringArray(forKey: key) ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ providers: [NSItemProvider]) {
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                guard let url else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.append(url) }
                }
            }
        }
    }

    func add(_ url: URL) { append(url) }

    private func append(_ url: URL) {
        guard !items.contains(url) else { return }
        items.append(url)
        save()
    }

    func convert(_ url: URL, _ action: FileConverter.Action) {
        working.insert(url)
        Task { [weak self] in
            do {
                let out = try await FileConverter.run(action, on: url)
                self?.append(out)
            } catch {
                NSSound.beep()
            }
            self?.working.remove(url)
        }
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func airDrop() {
        guard !items.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activateHalo()
        service.perform(withItems: items)
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.path), forKey: key)
    }
}
