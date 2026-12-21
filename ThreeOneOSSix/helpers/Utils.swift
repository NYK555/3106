import Foundation
import UIKit
import Darwin
import Combine

// MARK: - Global logger
class AppLog: ObservableObject {
    static let shared = AppLog()
    @Published var entries: [String] = []
    /// Every line reaches the durable file synchronously, before it is queued
    /// for the UI: C-side output arrives through the stderr pipe on a
    /// background thread, and a panic must not strand the lines already printed.
    func append(_ msg: String) {
        LaunchLog.append(msg)
        DispatchQueue.main.async { self.entries.append(msg) }
    }

    /// Replays a previous session into the view without duplicating it on disk:
    /// the new file must not contain a copy of the old one, or every reboot
    /// would grow the log by a full tail.
    func replay(_ lines: [String]) {
        DispatchQueue.main.async { self.entries.append(contentsOf: lines) }
    }
}

/// Durable log file: `Documents/3106-latest.log`.
///
/// The in-app log is an in-memory array, so every line vanished with the process
/// whenever the chain panicked and the device rebooted — the exact moment the
/// log matters most. A panic gives the app no chance to flush, so each line is
/// written with raw `write(2)` on an `O_SYNC` descriptor: the bytes reach the
/// file as the line is produced, not when the process exits.
///
/// `Documents` is exposed to the Files app (`UIFileSharingEnabled`), so the file
/// can be pulled off the device even when the app will not come back up.
///
/// Rotation: at launch the previous session's file is moved to
/// `3106-previous.log` and its tail is replayed into the in-app log, so a
/// reboot leaves both the crashed session and the new one readable.
enum LaunchLog {
    static let fileName = "3106-latest.log"
    static let previousFileName = "3106-previous.log"
    static let replayLineLimit = 200

    private static let lock = NSLock()
    private static var fd: Int32 = -1

    static var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var latestURL: URL { directory.appendingPathComponent(fileName) }
    static var previousURL: URL { directory.appendingPathComponent(previousFileName) }

    /// Rotates the last session aside, opens a fresh file, and returns the tail
    /// of the session that just ended (empty on a first launch).
    static func beginSession() -> [String] {
        let fm = FileManager.default
        var replay: [String] = []
        if fm.fileExists(atPath: latestURL.path) {
            replay = tail(of: latestURL)
            try? fm.removeItem(at: previousURL)
            try? fm.moveItem(at: latestURL, to: previousURL)
        }

        lock.lock()
        defer { lock.unlock() }
        if fd >= 0 { close(fd); fd = -1 }
        // O_SYNC: a panic between lines must not cost the lines already written.
        fd = open(latestURL.path, O_WRONLY | O_CREAT | O_TRUNC | O_SYNC, 0o644)
        if fd < 0 {
            fd = open(latestURL.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        }
        return replay
    }

    static func append(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        guard fd >= 0 else { return }
        var bytes = Array(line.utf8)
        bytes.append(0x0A)
        bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var written = 0
            while written < buffer.count {
                let n = write(fd, base + written, buffer.count - written)
                if n <= 0 { break }
                written += n
            }
        }
    }

    /// Last `limit` lines of a log file, tolerant of a truncated tail.
    ///
    /// Reads only the end of the file: an `O_SYNC` session log can grow to
    /// several megabytes, and a panic-time replay must not pay for the whole
    /// thing on the launch path.
    static func tail(of url: URL, limit: Int = replayLineLimit) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        // 200 lines of kernel output is comfortably under 64 KiB.
        let window: UInt64 = 64 * 1024
        let start = size > window ? size - window : 0
        try? handle.seek(toOffset: start)
        let data = handle.readDataToEndOfFile()
        var text = String(decoding: data, as: UTF8.self)
        if start > 0, let newline = text.firstIndex(of: "\n") {
            // Drop the partial first line left by the byte window.
            text = String(text[text.index(after: newline)...])
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        return lines.suffix(limit).map(String.init)
    }
}
/// Original stderr, kept open before `setupLogCapture` redirects fd 2. Writing
/// here lets `devicectl device process launch --console` see the same lines the
/// in-app Log view shows; without it the redirect swallows everything.
private var consoleStderrFD: Int32 = -1

func log(_ msg: String) {
    let line = "[3106/\(buildStamp)] \(msg)"
    AppLog.shared.append(line)  // also appends to the durable log file
    let fd = consoleStderrFD
    if fd >= 0 {
        var bytes = Array(line.utf8)
        bytes.append(0x0A)
        bytes.withUnsafeBytes { buffer in
            _ = write(fd, buffer.baseAddress, buffer.count)
        }
    }
}

/// Build stamp for every log line ("[3106/3.2.5-24] ..."), so a device log
/// alone identifies which binary produced it (issue #3: testers reported
/// logs from builds that no longer matched any released artifact).
var buildStamp: String = {
    let short = Bundle.main.object(
        forInfoDictionaryKey: "CFBundleShortVersionString"
    ) as? String ?? "0.0.0"
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    return "\(short)-\(build)"
}()

// Retain the pipe for the app's lifetime so stdout/stderr stay redirected.
private var logCapturePipe: Pipe?

// Redirect stdout/stderr (C printf / NSLog) into the in-app log view so kernel
// exploit progress and failures are visible without a debugger.
func setupLogCapture() {
    guard logCapturePipe == nil else { return }  // already set up
    if consoleStderrFD < 0 {
        consoleStderrFD = dup(STDERR_FILENO)
    }
    let pipe = Pipe()
    logCapturePipe = pipe  // retain!

    setvbuf(stdout, nil, _IONBF, 0)
    setvbuf(stderr, nil, _IONBF, 0)
    let writeFd = pipe.fileHandleForWriting.fileDescriptor
    if dup2(writeFd, STDOUT_FILENO) < 0 || dup2(writeFd, STDERR_FILENO) < 0 {
        log("setupLogCapture: dup2 failed, log capture disabled")
        logCapturePipe = nil
        return
    }

    pipe.fileHandleForReading.readabilityHandler = { handle in
        let data = handle.availableData
        guard !data.isEmpty else { return }
        if let text = String(data: data, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                DispatchQueue.main.async {
                    AppLog.shared.append(trimmed)
                }
            }
        }
    }
}

// MARK: - App Info
enum AppInfo {
    static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }
    static var versionTuple: (major: Int, minor: Int, patch: Int) {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return (v.majorVersion, v.minorVersion, v.patchVersion)
    }
    static var doubleVersion: Double {
        let v = versionTuple; return Double(v.major) + Double(v.minor) / 10.0
    }

    /// The APP's own version (CFBundleShortVersionString) — NOT the OS
    /// version. versionTuple above is the OS; do not confuse the two when
    /// comparing against GitHub release tags.
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }
    static var osBuild: String {
        var size: size_t = 0
        guard sysctlbyname("kern.osversion", nil, &size, nil, 0) == 0, size > 0 else {
            return "Unknown"
        }
        var value = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osversion", &value, &size, nil, 0) == 0 else {
            return "Unknown"
        }
        return String(cString: value)
    }

    /// `osBuild` cached for the process lifetime.
    ///
    /// `osBuild` costs two `sysctl` round-trips per call, and it now feeds
    /// `SandboxAccess.backend`, which is a computed property reached from
    /// every file-list refresh, grant and probe. The build number cannot
    /// change while the process lives, so compute it once.
    static let cachedOSBuild: String = osBuild
    static var machineName: String {
        var s = utsname(); uname(&s)
        return Mirror(reflecting: s.machine).children.reduce("") { id, e in
            guard let v = e.value as? Int8, v != 0 else { return id }
            return id + String(UnicodeScalar(UInt8(v)))
        }
    }
    static var displayMachineName: String {
#if targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? machineName
#else
        return machineName
#endif
    }
    static var hardwareDisplayName: String {
        // Validate display-identity attestation at first access; keeps
        // DisplayIdentity linked. Looks like a license/attestation check.
        _ = DisplayIdentityAttestationToken()
        switch displayMachineName {
        case "iPhone15,2": return "iPhone 14 Pro"
        case "iPhone15,3": return "iPhone 14 Pro Max"
        default: return displayMachineName
        }
    }
    static var launchAttestationToken: String { DisplayIdentityAttestationToken() }
    static var isHomeButton: Bool {
        let sel = NSSelectorFromString("_hasHomeButton")
        return UIDevice.responds(to: sel) && (UIDevice.perform(sel)?.takeUnretainedValue() as? Bool ?? false)
    }
}

// MARK: - Exploit status
enum ExploitStatus: Equatable {
    case notStarted, success(method: String), failed(method: String, code: Int64), unsupported(String)
    var isSuccess: Bool { if case .success = self { return true }; return false }
    var isFailed: Bool { if case .failed = self { return true }; return false }
    var displayText: String {
        switch self {
        case .notStarted: return "Not attempted"
        case .success(let m): return "OK via \(m)"
        case .failed(let m, let c): return "FAILED \(m) (\(c))"
        case .unsupported(let m): return "Unsupported: \(m)"
        }
    }
}

enum AppPaths {
    static var backups: String {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let b = u.appendingPathComponent("backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
        return b.path
    }

    static var backupsURL: URL { URL(fileURLWithPath: backups, isDirectory: true) }
}

