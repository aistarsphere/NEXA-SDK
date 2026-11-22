import AppKit
import ServiceManagement
import WakeEngine

// AmeerHelper [--models DIR]          menu-bar helper (normal launch)
// AmeerHelper --score-wav FILE [--models DIR]
//     runs the wake detector over a 16 kHz mono 16-bit WAV and prints the
//     window count, the highest score and the wakes (offline check; no mic).
let args = CommandLine.arguments
func arg(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
let models = arg("--models").map { URL(fileURLWithPath: $0) }
    ?? Bundle.main.resourceURL!.appendingPathComponent("wake")

if let wav = arg("--score-wav") {
    do {
        var wakes: [Float] = []
        var windows = 0
        let (d, phrase) = try WakeModels.detector(directory: models) { wakes.append($0) }
        d.onScore = { _ in windows += 1 }
        try d.accept(try readWav16(URL(fileURLWithPath: wav)))
        print("phrase=\(phrase.id) threshold=\(phrase.threshold) hits=\(phrase.hits) windows=\(windows) "
            + "max=\(String(format: "%.4f", d.maxScore)) wakes=\(wakes.count)")
        exit(0)
    } catch {
        FileHandle.standardError.write("score-wav: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

// AmeerHelper --login register|unregister|status  (run the binary inside
// AmeerHelper.app): the "Start at login" item without the menu.
if let cmd = arg("--login") {
    let s = SMAppService.mainApp
    do {
        switch cmd {
        case "register": try s.register()
        case "unregister": try s.unregister()
        default: break
        }
    } catch {
        print("login \(cmd) failed: \(error)")
    }
    let names = [SMAppService.Status.notRegistered: "notRegistered", .enabled: "enabled",
                 .requiresApproval: "requiresApproval", .notFound: "notFound"]
    print("login item status: \(names[s.status] ?? "\(s.status.rawValue)")")
    exit(0)
}

// One helper per user session.
let me = Bundle.main.bundleIdentifier ?? "com.nexa.ameer.helper"
if NSRunningApplication.runningApplications(withBundleIdentifier: me)
    .contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = HelperApp(modelsDir: models)
app.delegate = delegate
app.run()

/// 16-bit PCM WAV, 16 kHz mono -> floats in [-1, 1).
func readWav16(_ url: URL) throws -> [Float] {
    let d = [UInt8](try Data(contentsOf: url))
    var p = 12
    var rate = 0, channels = 0, bits = 0
    func u32(_ o: Int) -> Int { Int(UInt32(d[o]) | UInt32(d[o + 1]) << 8 | UInt32(d[o + 2]) << 16 | UInt32(d[o + 3]) << 24) }
    while p + 8 <= d.count {
        let id = String(bytes: d[p..<p + 4], encoding: .ascii) ?? ""
        let size = u32(p + 4)
        if id == "fmt " {
            channels = Int(d[p + 10]) | Int(d[p + 11]) << 8
            rate = u32(p + 12)
            bits = Int(d[p + 22]) | Int(d[p + 23]) << 8
        } else if id == "data" {
            guard rate == 16_000, channels == 1, bits == 16 else {
                throw NSError(domain: "wav", code: 2, userInfo: [NSLocalizedDescriptionKey: "need 16 kHz mono 16-bit"])
            }
            return stride(from: p + 8, to: min(p + 8 + size, d.count) - 1, by: 2).map {
                Float(Int16(bitPattern: UInt16(d[$0]) | UInt16(d[$0 + 1]) << 8)) / 32768
            }
        }
        p += 8 + size + (size & 1)
    }
    throw NSError(domain: "wav", code: 1)
}
