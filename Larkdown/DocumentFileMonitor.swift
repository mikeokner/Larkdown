import CryptoKit
import Foundation

/// Monitors a single file URL for both in-place writes and atomic replacements.
final class DocumentFileMonitor {
    var onChange: (() -> Void)?

    private final class WatchResources {
        var fileSource: DispatchSourceFileSystemObject?
        var directorySource: DispatchSourceFileSystemObject?
        var debounceWorkItem: DispatchWorkItem?

        func cancelAll() {
            debounceWorkItem?.cancel()
            debounceWorkItem = nil
            fileSource?.cancel()
            fileSource = nil
            directorySource?.cancel()
            directorySource = nil
        }

        deinit {
            cancelAll()
        }
    }

    private let resources = WatchResources()
    private let monitorQueue = DispatchQueue(label: "Larkdown.fileMonitor", qos: .utility)
    private var watchedURL: URL?
    private var generation = 0

    static func fileDigest(at url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return nil
        }
        return digest(of: data)
    }

    static func digest(of data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    func start(watching url: URL) {
        let standardizedURL = url.standardizedFileURL
        generation += 1
        let currentGeneration = generation
        resources.cancelAll()
        watchedURL = standardizedURL
        attachFileOrDirectorySource(for: standardizedURL, generation: currentGeneration)
    }

    func stop() {
        generation += 1
        watchedURL = nil
        resources.cancelAll()
    }

    private func attachFileOrDirectorySource(for url: URL, generation: Int) {
        guard generation == self.generation else {
            return
        }

        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            attachDirectorySource(for: url, generation: generation)
            return
        }

        resources.directorySource?.cancel()
        resources.directorySource = nil

        let mask: DispatchSource.FileSystemEvent = [.write, .extend, .attrib, .link, .rename, .delete, .revoke]
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: mask, queue: monitorQueue)
        source.setCancelHandler {
            close(fd)
        }
        source.setEventHandler { [weak self, weak source] in
            guard let source else { return }
            let flags = source.data
            DispatchQueue.main.async { [weak self] in
                self?.handleFileEvent(flags: flags, url: url, generation: generation)
            }
        }
        resources.fileSource = source
        source.resume()
    }

    private func attachDirectorySource(for url: URL, generation: Int) {
        guard generation == self.generation, resources.directorySource == nil else {
            return
        }

        let directoryURL = url.deletingLastPathComponent()
        let dirFD = open(directoryURL.path, O_EVTONLY)
        guard dirFD >= 0 else {
            return
        }

        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: dirFD, eventMask: [.write], queue: monitorQueue)
        source.setCancelHandler {
            close(dirFD)
        }
        source.setEventHandler { [weak self] in
            DispatchQueue.main.async { [weak self] in
                self?.handleDirectoryEvent(for: url, generation: generation)
            }
        }
        resources.directorySource = source
        source.resume()
    }

    private func handleFileEvent(flags: DispatchSource.FileSystemEvent, url: URL, generation: Int) {
        guard generation == self.generation else {
            return
        }

        if !flags.intersection([.delete, .rename, .revoke, .link]).isEmpty {
            resources.fileSource?.cancel()
            resources.fileSource = nil
            attachFileOrDirectorySource(for: url, generation: generation)
        }

        scheduleChangeNotification(generation: generation)
    }

    private func handleDirectoryEvent(for url: URL, generation: Int) {
        guard generation == self.generation else {
            return
        }

        if FileManager.default.fileExists(atPath: url.path) {
            attachFileOrDirectorySource(for: url, generation: generation)
            scheduleChangeNotification(generation: generation)
        }
    }

    private func scheduleChangeNotification(generation: Int) {
        guard generation == self.generation else {
            return
        }

        resources.debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, generation == self.generation else {
                return
            }
            self.onChange?()
        }
        resources.debounceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150), execute: workItem)
    }
}
