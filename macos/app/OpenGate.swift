// ZVE1 Open Gate: a window in front of the kit's own tools for a ZV-E1 (firmware 2.02) set to PAL.
// It adds nothing to what is sent to the camera: each button starts zv_apply.py or zv_run.py with the same arguments as the
// zve1_pal_*.command launchers, through sudo, and shows what the tool prints.
// Admin rights: sudo asks through macOS itself. With Touch ID switched on for sudo (/etc/pam.d/sudo_local, Apple's own switch)
// that is a fingerprint; without it, or when Touch ID is cancelled, sudo asks for the password through askpass.sh.
// This app never sees the password.
//   ZVE1OpenGate --cli apply|apply3840|putback|putback3840|check [--dry]     the same run without the window (for testing)
import SwiftUI
import AppKit

let firmware = "2.02"
let sudoLocal = "/etc/pam.d/sudo_local"

enum Size: String, CaseIterable, Identifiable {
    case full = "4224 × 2816 (full sensor)"
    case uhd = "3840 × 2560"
    var id: String { rawValue }
}

enum Action {
    case apply(Size), putback(Size), check

    var title: String {
        switch self {
        case .apply: return "Apply"
        case .putback: return "Put back"
        case .check: return "Read-only check"
        }
    }
    var tool: String {
        if case .check = self { return "zv_run.py" }
        return "zv_apply.py"
    }
    /// The arguments of the matching zve1_pal_*.command launcher.
    var arguments: [String] {
        switch self {
        case .apply(.full): return ["apply4224pal25", "--rate300", "--ddx", "--firmware-shown", firmware, "--yes"]
        case .apply(.uhd): return ["applypal25", "--active", "--ddx", "--firmware-shown", firmware, "--yes"]
        case .putback(.full): return ["putback4224pal25", "--rate300", "--ddx", "--firmware-shown", firmware, "--yes"]
        case .putback(.uhd): return ["putbackpal25", "--active", "--ddx", "--firmware-shown", firmware, "--yes"]
        case .check: return ["check", "--go", "--firmware-shown", firmware]
        }
    }
    var writes: Bool {
        if case .check = self { return false }
        return true
    }
}

enum Phase: Equatable {
    case idle
    case running(String)
    case passed(String)
    case stopped(String)
}

struct Kit {
    let root: String
    var python: String { root + "/macos/.venv/bin/python" }
    var tools: String { root + "/windows/tools/camera_tests/CT6_memory_read_check" }
    var results: String { root + "/windows/camera_private" }

    static func find() -> Kit {
        if let p = Bundle.main.infoDictionary?["KitPath"] as? String, FileManager.default.fileExists(atPath: p + "/macos/run.sh") {
            return Kit(root: p)
        }
        return Kit(root: NSHomeDirectory() + "/zve1-open-gate")
    }
    var problem: String? {
        let fm = FileManager.default
        if !fm.fileExists(atPath: tools + "/zv_apply.py") { return "The kit was not found at \(root). Build the app again from the kit's macos/app folder." }
        if !fm.isExecutableFile(atPath: python) { return "The kit's Python is missing: run macos/setup.command once." }
        return nil
    }
}

func touchIDForSudo() -> Bool {
    guard let text = try? String(contentsOfFile: sudoLocal, encoding: .utf8) else { return false }
    return text.split(separator: "\n").contains { line in
        let t = line.trimmingCharacters(in: .whitespaces)
        return !t.hasPrefix("#") && t.contains("pam_tid.so")
    }
}

final class Runner: ObservableObject {
    @Published var phase: Phase = .idle
    @Published var log = ""
    @Published var touchID = touchIDForSudo()
    let kit = Kit.find()
    private var process: Process?
    var onLine: ((String) -> Void)?
    var onEnd: ((Int32) -> Void)?

    var busy: Bool { if case .running = phase { return true }; return false }

    func start(_ action: Action, dry: Bool) {
        guard !busy else { return }
        if let p = kit.problem { phase = .stopped(p); return }
        log = ""
        phase = .running(action.title + (dry ? " (dry run)" : ""))
        let script = kit.tools + "/" + action.tool
        var args = action.arguments
        let p = Process()
        var env = ProcessInfo.processInfo.environment
        if dry && action.writes {
            // --dry-run sends nothing and needs no admin rights, as in run.sh.
            args.append("--dry-run")
            p.executableURL = URL(fileURLWithPath: kit.python)
            p.arguments = ["-u", "-I", "-B", script] + args
        } else if dry {
            append("The read-only check has no dry run: it only reads. Nothing was started.\n")
            phase = .idle
            return
        } else {
            // The same root shell as run.sh: it gives the saved sessions back to the user afterwards.
            let shell = "trap : INT; private=$1; shift; \"$@\"; status=$?; [ -d \"$private\" ] && chown -R \"$SUDO_UID:$SUDO_GID\" \"$private\"; exit $status"
            env["SUDO_ASKPASS"] = Bundle.main.path(forResource: "askpass", ofType: "sh") ?? "/usr/bin/false"
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            p.arguments = ["-A", "-p", "ZVE1 Open Gate needs admin rights to take the camera over from macOS's USB driver. Password:",
                           "/bin/bash", "-c", shell, "run", kit.results, kit.python, "-u", "-I", "-B", script] + args
        }
        p.environment = env
        p.currentDirectoryURL = URL(fileURLWithPath: kit.root + "/macos")
        p.standardInput = FileHandle.nullDevice          // a question nobody can answer ends the tool instead of hanging it
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            let s = String(decoding: d, as: UTF8.self)
            DispatchQueue.main.async { self?.append(s) }
        }
        p.terminationHandler = { [weak self] proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            let rest = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !rest.isEmpty { self.append(rest) }
                self.finish(action, status: proc.terminationStatus, dry: dry)
            }
        }
        do { try p.run(); process = p } catch { phase = .stopped("Could not start: \(error.localizedDescription)") }
    }

    private func append(_ s: String) {
        log += s
        if log.count > 400_000 { log = String(log.suffix(300_000)) }
        onLine?(s)
    }

    private func finish(_ action: Action, status: Int32, dry: Bool) {
        process = nil
        touchID = touchIDForSudo()
        let lines = log.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let stop = lines.last { $0.hasPrefix("STOPPED") }
        let passed = lines.last { $0.hasPrefix("All ") && $0.contains("steps passed") }
        let verdict = lines.last { $0.contains("VERDICT") }
        if let stop = stop {
            phase = .stopped(stop)
        } else if status != 0 {
            let last = lines.last ?? "no output"
            phase = .stopped(last.contains("a password is required") || last.contains("incorrect password") || last.contains("no password was provided")
                             ? "Admin rights were not given. Nothing was sent." : last)
        } else if dry {
            phase = .passed("Dry run finished. Nothing was sent to the camera.")
        } else if case .check = action {
            phase = .passed(verdict ?? "The check finished.")
        } else if let passed = passed {
            phase = .passed(passed)
        } else {
            phase = .passed(lines.last ?? "Finished.")
        }
        onEnd?(status)
    }

    /// Apple's own switch: the line `auth sufficient pam_tid.so` in /etc/pam.d/sudo_local. Asked for with the password, once.
    func turnOnTouchID() {
        let sh = "L=\(sudoLocal); if [ -f $L ]; then { echo 'auth       sufficient     pam_tid.so'; cat $L; } > $L.new && mv $L.new $L; "
            + "else sed 's/^#auth/auth/' $L.template > $L; fi; chmod 444 $L"
        let src = "do shell script \"\(sh)\" with prompt \"ZVE1 Open Gate wants to switch on Touch ID for admin commands (sudo).\" with administrator privileges"
        DispatchQueue.global().async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", src]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
            DispatchQueue.main.async { self.touchID = touchIDForSudo() }
        }
    }
}

/// The tool's output in a real scrolling text view: it stays inside its frame and follows the last line.
struct LogView: NSViewRepresentable {
    let text: String
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        view.textContainerInset = NSSize(width: 6, height: 6)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let view = scroll.documentView as! NSTextView
        guard view.string != text else { return }
        view.string = text
        view.scrollToEndOfDocument(nil)
    }
}

struct ContentView: View {
    @EnvironmentObject var runner: Runner
    @AppStorage("size") private var size: Size = .full
    @State private var dry = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("ZV-E1 Open Gate").font(.title2.bold())
                Text("PAL · firmware \(firmware)").foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $size) { ForEach(Size.allCases) { Text($0.rawValue).tag($0) } }
                    .labelsHidden().frame(width: 220).disabled(runner.busy)
            }
            if !runner.touchID {
                HStack {
                    Image(systemName: "touchid").font(.title3)
                    Text("Touch ID for admin rights is off, so macOS will ask for your password.")
                    Spacer()
                    Button("Turn on Touch ID…") { runner.turnOnTouchID() }
                }
                .padding(10).background(.yellow.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
            }
            GroupBox("Before Apply") {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Battery out for 10 seconds, then back in", systemImage: "1.circle")
                    Label("Power on in stills mode (not movie)", systemImage: "2.circle")
                    Label("USB cable in, choose Image Transfer (MSC) on the camera", systemImage: "3.circle")
                    Label("Leave the camera on and the card in until this says it passed", systemImage: "4.circle")
                }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
            }
            HStack(spacing: 10) {
                Button { runner.start(.apply(size), dry: dry) } label: {
                    Label("Apply open gate", systemImage: runner.touchID ? "touchid" : "lock.open").frame(minWidth: 150)
                }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                Button("Put back") { runner.start(.putback(size), dry: dry) }.controlSize(.large)
                Button("Check camera") { runner.start(.check, dry: false) }.controlSize(.large)
                    .help("Reads only. Tells you whether the camera is ready and which system it is set to.")
                Spacer()
                Toggle("Dry run", isOn: $dry).help("Shows the steps without sending anything. Needs no camera and no admin rights.")
            }.disabled(runner.busy)
            status
            Text("What the tool printed").font(.caption).foregroundStyle(.secondary)
            LogView(text: runner.log)
                .frame(maxWidth: .infinity, minHeight: 200, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            HStack {
                Button("Open results folder") { NSWorkspace.shared.open(URL(fileURLWithPath: runner.kit.results)) }.controlSize(.small)
                Spacer()
                Text("Memory only: a battery pull or a card pull returns the camera to stock.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(18).frame(minWidth: 680, minHeight: 560)
    }

    @ViewBuilder var status: some View {
        switch runner.phase {
        case .idle:
            Label("Ready.", systemImage: "circle").foregroundStyle(.secondary)
        case .running(let what):
            HStack { ProgressView().controlSize(.small); Text("\(what) is running. Do not unplug or switch off the camera.").bold() }
        case .passed(let text):
            Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green).textSelection(.enabled)
        case .stopped(let text):
            Label(text, systemImage: "xmark.octagon.fill").foregroundStyle(.red).textSelection(.enabled)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var runner: Runner?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !(runner?.busy ?? false) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard runner?.busy == true else { return .terminateNow }
        let a = NSAlert()
        a.messageText = "A run is still talking to the camera"
        a.informativeText = "Quitting does not stop it, and you would not see how it ended. Wait until it says it passed or stopped."
        a.addButton(withTitle: "Keep waiting")
        a.addButton(withTitle: "Quit anyway")
        return a.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }
}

struct OpenGateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var runner = Runner()
    var body: some Scene {
        Window("ZVE1 Open Gate", id: "main") {
            ContentView().environmentObject(runner).onAppear { delegate.runner = runner }
        }.windowResizability(.contentMinSize)
    }
}

@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--cli"), i + 1 < args.count else { OpenGateApp.main(); return }
        let actions: [String: Action] = ["apply": .apply(.full), "apply3840": .apply(.uhd), "putback": .putback(.full),
                                         "putback3840": .putback(.uhd), "check": .check]
        guard let action = actions[args[i + 1]] else { print("unknown action"); exit(2) }
        let r = Runner()
        r.onLine = { FileHandle.standardOutput.write($0.data(using: .utf8)!) }
        r.onEnd = { status in print("[app] phase: \(r.phase)"); exit(status) }
        r.start(action, dry: args.contains("--dry"))
        if !r.busy { print("[app] phase: \(r.phase)"); exit(1) }
        RunLoop.main.run()
    }
}
