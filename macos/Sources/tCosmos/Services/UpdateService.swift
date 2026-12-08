import AppKit
import Foundation

public struct SemVer: Comparable, Equatable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(parsing raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["macos-v", "windows-v", "macos-", "windows-", "v", "V"] {
            if s.hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count))
                break
            }
        }
        if let dashIdx = s.firstIndex(of: "-") {
            s = String(s[..<dashIdx])
        }
        if let plusIdx = s.firstIndex(of: "+") {
            s = String(s[..<plusIdx])
        }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2 && parts.count <= 3 else { return nil }
        guard let maj = Int(parts[0]), let min = Int(parts[1]) else { return nil }
        let pat: Int
        if parts.count == 3 {
            guard let p = Int(parts[2]) else { return nil }
            pat = p
        } else {
            pat = 0
        }
        guard maj >= 0, min >= 0, pat >= 0 else { return nil }
        self.major = maj
        self.minor = min
        self.patch = pat
    }

    public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public struct GitHubReleaseAsset: Codable, Equatable, Sendable {
    public let name: String
    public let browserDownloadUrl: String
    public let size: Int64

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadUrl = "browser_download_url"
        case size
    }
}

public struct GitHubRelease: Codable, Equatable, Sendable {
    public let tagName: String
    public let name: String?
    public let body: String?
    public let draft: Bool
    public let prerelease: Bool
    public let htmlUrl: String
    public let publishedAt: String?
    public let assets: [GitHubReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case draft
        case prerelease
        case htmlUrl = "html_url"
        case publishedAt = "published_at"
        case assets
    }
}

public struct AvailableRelease: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let releaseNotes: String
    public let htmlUrl: String
    public let assetName: String
    public let downloadUrl: String
    public let assetSize: Int64
}

public enum UpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case available(AvailableRelease)
    case downloading(AvailableRelease, progress: Double?)
    case installing(AvailableRelease)
    case failed(message: String, release: AvailableRelease?)

    public var availableRelease: AvailableRelease? {
        switch self {
        case .available(let rel),
             .downloading(let rel, _),
             .installing(let rel):
            return rel
        case .failed(_, let rel):
            return rel
        case .idle, .checking, .upToDate:
            return nil
        }
    }

    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .installing:
            return true
        case .idle, .upToDate, .available, .failed:
            return false
        }
    }
}

public enum UpdateError: LocalizedError, Sendable {
    case invalidEndpoint
    case httpStatus(Int)
    case invalidArchive(String)
    case permissionDenied(String)
    case processFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "Invalid update feed URL."
        case .httpStatus(let code):
            return "GitHub Releases returned HTTP \(code)."
        case .invalidArchive(let reason):
            return "Downloaded update package is invalid: \(reason)"
        case .permissionDenied(let path):
            return "Cannot write to \(path) to replace tCosmos.app."
        case .processFailed(let msg):
            return msg
        }
    }
}

public actor UpdateService {
    public static let repoOwner = "stoicul"
    public static let repoName = "tcosmos"
    public static let tagPrefix = "macos-v"

    private var cachedETag: String?
    private var cachedReleases: [GitHubRelease] = []

    public init() {}

    public static var currentVersion: String {
        if let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "0.1.0"
    }

    public static func selectLatestUpdate(
        from releases: [GitHubRelease],
        currentVersion: String = UpdateService.currentVersion,
        tagPrefix: String = UpdateService.tagPrefix
    ) -> AvailableRelease? {
        let currentSemVer = SemVer(parsing: currentVersion) ?? SemVer(major: 0, minor: 0, patch: 0)
        var best: (ver: SemVer, release: AvailableRelease)?

        for release in releases {
            guard !release.draft, !release.prerelease else { continue }
            guard release.tagName.hasPrefix(tagPrefix) else { continue }
            guard let ver = SemVer(parsing: release.tagName), ver > currentSemVer else { continue }
            guard let asset = pickMacAsset(from: release.assets) else { continue }

            let candidate = AvailableRelease(
                version: "\(ver.major).\(ver.minor).\(ver.patch)",
                tagName: release.tagName,
                releaseNotes: release.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                htmlUrl: release.htmlUrl,
                assetName: asset.name,
                downloadUrl: asset.browserDownloadUrl,
                assetSize: asset.size
            )
            if let existing = best {
                if ver > existing.ver {
                    best = (ver, candidate)
                }
            } else {
                best = (ver, candidate)
            }
        }

        return best?.release
    }

    private static func pickMacAsset(from assets: [GitHubReleaseAsset]) -> GitHubReleaseAsset? {
        let zips = assets.filter {
            $0.name.lowercased().hasSuffix(".zip") && !$0.browserDownloadUrl.isEmpty
        }
        if let armZip = zips.first(where: { $0.name.lowercased().contains("arm64") }) {
            return armZip
        }
        if let appZip = zips.first(where: { $0.name.lowercased().contains("macos") || $0.name.lowercased().contains("tcosmos") }) {
            return appZip
        }
        return zips.first
    }

    public func checkForUpdate(force: Bool = false) async throws -> AvailableRelease? {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repoOwner)/\(Self.repoName)/releases?per_page=30") else {
            throw UpdateError.invalidEndpoint
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("tCosmos-macOS/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        if !force, let etag = cachedETag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.httpStatus(-1)
        }

        if http.statusCode == 304 {
            return Self.selectLatestUpdate(from: cachedReleases)
        }

        guard (200...299).contains(http.statusCode) else {
            throw UpdateError.httpStatus(http.statusCode)
        }

        if let newETag = http.value(forHTTPHeaderField: "ETag") {
            cachedETag = newETag
        }

        let releases = try JSONDecoder().decode([GitHubRelease].self, from: data)
        cachedReleases = releases
        return Self.selectLatestUpdate(from: releases)
    }

    public func downloadUpdate(
        _ release: AvailableRelease,
        onProgress: @escaping @Sendable (Double?) -> Void
    ) async throws -> (workDir: URL, appBundleURL: URL) {
        guard let url = URL(string: release.downloadUrl) else {
            throw UpdateError.invalidEndpoint
        }

        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tCosmos-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

        let zipURL = workDir.appendingPathComponent(release.assetName)
        let downloadedTempURL = try await downloadFileWithProgress(
            from: url,
            expectedSize: release.assetSize,
            onProgress: onProgress
        )

        if FileManager.default.fileExists(atPath: zipURL.path) {
            try FileManager.default.removeItem(at: zipURL)
        }
        try FileManager.default.moveItem(at: downloadedTempURL, to: zipURL)

        let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

        try runCheckedProcess(
            executable: "/usr/bin/ditto",
            arguments: ["-x", "-k", zipURL.path, extractDir.path]
        )

        guard let newAppURL = findAppBundle(in: extractDir) else {
            throw UpdateError.invalidArchive("Could not find tCosmos.app inside \(release.assetName).")
        }

        let executableURL = newAppURL
            .appendingPathComponent("Contents/MacOS/tCosmos")
        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw UpdateError.invalidArchive("Missing executable inside updated tCosmos.app.")
        }

        // Strip quarantine attributes and ensure clean local ad-hoc signature before swapping.
        _ = try? runCheckedProcess(
            executable: "/usr/bin/xattr",
            arguments: ["-cr", newAppURL.path]
        )
        _ = try? runCheckedProcess(
            executable: "/usr/bin/codesign",
            arguments: ["--force", "--deep", "--sign", "-", newAppURL.path]
        )

        return (workDir, newAppURL)
    }

    public nonisolated func targetInstallURL() -> URL {
        let current = Bundle.main.bundleURL
        if current.pathExtension.lowercased() == "app" {
            return current
        }
        return URL(fileURLWithPath: "/Applications/tCosmos.app")
    }

    public nonisolated func launchInstallerAndExit(
        workDir: URL,
        newAppURL: URL,
        onBeforeTerminate: @escaping @MainActor () -> Void
    ) async throws {
        let targetAppURL = targetInstallURL()
        let parentDir = targetAppURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDir.path) else {
            throw UpdateError.permissionDenied(parentDir.path)
        }

        await MainActor.run {
            onBeforeTerminate()
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        PID="$1"
        NEW_APP="$2"
        TARGET_APP="$3"
        WORK_DIR="$4"
        BACKUP_APP="${WORK_DIR}/backup.app"

        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 150 ]; do
            sleep 0.1
            i=$((i + 1))
        done

        if [ -e "$TARGET_APP" ]; then
            mv "$TARGET_APP" "$BACKUP_APP" || exit 1
        fi

        if mv "$NEW_APP" "$TARGET_APP"; then
            rm -rf "$WORK_DIR"
            /usr/bin/open -n "$TARGET_APP"
        else
            if [ -e "$BACKUP_APP" ]; then
                mv "$BACKUP_APP" "$TARGET_APP" 2>/dev/null || true
            fi
            exit 1
        fi
        """

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [
            "-c",
            script,
            "tcosmos-updater",
            String(pid),
            newAppURL.path,
            targetAppURL.path,
            workDir.path
        ]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()

        await MainActor.run {
            NSApp.terminate(nil)
        }
    }

    private func downloadFileWithProgress(
        from url: URL,
        expectedSize: Int64,
        onProgress: @escaping @Sendable (Double?) -> Void
    ) async throws -> URL {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        request.setValue("tCosmos-macOS/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")

        let delegate = DownloadProgressDelegate(expectedSizeFallback: expectedSize, onProgress: onProgress)
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        return try await withCheckedThrowingContinuation { continuation in
            delegate.setContinuation(continuation)
            let task = session.downloadTask(with: request)
            task.resume()
        }
    }

    private func findAppBundle(in directory: URL) -> URL? {
        let direct = directory.appendingPathComponent("tCosmos.app", isDirectory: true)
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        if let topApp = children.first(where: { $0.pathExtension.lowercased() == "app" }) {
            return topApp
        }
        for child in children {
            let nested = child.appendingPathComponent("tCosmos.app", isDirectory: true)
            if FileManager.default.fileExists(atPath: nested.path) {
                return nested
            }
        }
        return nil
    }

    @discardableResult
    private func runCheckedProcess(executable: String, arguments: [String]) throws -> String {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        if proc.terminationStatus != 0 {
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw UpdateError.processFailed(
                "\(executable) exited with \(proc.terminationStatus)\(errText.isEmpty ? "" : ": \(errText)")"
            )
        }
        return String(data: outData, encoding: .utf8) ?? ""
    }
}

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let expectedSizeFallback: Int64
    private let onProgress: @Sendable (Double?) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var finished = false

    init(expectedSizeFallback: Int64, onProgress: @escaping @Sendable (Double?) -> Void) {
        self.expectedSizeFallback = expectedSizeFallback
        self.onProgress = onProgress
    }

    func setContinuation(_ cont: CheckedContinuation<URL, Error>) {
        lock.lock()
        continuation = cont
        lock.unlock()
    }

    private func complete(with result: Result<URL, Error>) {
        lock.lock()
        guard !finished, let cont = continuation else {
            lock.unlock()
            return
        }
        finished = true
        continuation = nil
        lock.unlock()
        cont.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedSizeFallback
        if total > 0 {
            let ratio = min(1.0, max(0.0, Double(totalBytesWritten) / Double(total)))
            onProgress(ratio)
        } else {
            onProgress(nil)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            complete(with: .failure(UpdateError.httpStatus(http.statusCode)))
            return
        }
        let copiedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("tCosmos-dl-\(UUID().uuidString).zip")
        do {
            try FileManager.default.copyItem(at: location, to: copiedURL)
            onProgress(1.0)
            complete(with: .success(copiedURL))
        } catch {
            complete(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            complete(with: .failure(error))
        }
    }
}
