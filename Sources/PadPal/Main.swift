import Foundation

@main
enum Main {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first, !cmd.hasPrefix("-") else { MainActor.assumeIsolated { PadPalApp.main() }; return }
        exit(runCommand(cmd, Array(args.dropFirst())))
    }

    /// Command-line tools: status, edit, inspect, backup, setup, restore, layers, dump.
    static func runCommand(_ cmd: String, _ args: [String]) -> Int32 {
        if cmd == "status" {
            DistributedNotificationCenter.default().postNotificationName(
                statusNotification, object: args.first ?? "clear", userInfo: nil, deliverImmediately: true)
            return 0
        }
        if cmd == "edit" {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("local.padpal.edit"), object: nil, userInfo: nil, deliverImmediately: true)
            return 0
        }
        if cmd == "inspect" {
            guard let path = args.first, let data = FileManager.default.contents(atPath: path), let layouts = readLayouts(data) else {
                print("inspect needs a PadPal layout file"); return 2
            }
            let risks = layouts.flatMap(\.riskLines)
            print("\(layouts.count) layout\(layouts.count == 1 ? "" : "s"): \(layouts.map(\.name).joined(separator: ", "))")
            print(risks.isEmpty ? "No shell commands, things to open, or macros." : "\(risks.count) action\(risks.count == 1 ? "" : "s") to read before importing:\n\n" + risks.joined(separator: "\n\n"))
            return 0
        }
        if cmd == "layers", let path = args.first {
            // A saved backup instead of the pad itself.
            guard let data = FileManager.default.contents(atPath: path), let b = try? JSONDecoder().decode(PadBackup.self, from: data) else {
                print("\(path) isn't a pad backup"); return 2
            }
            printLayers(b)
            return 0
        }
        guard ["backup", "setup", "restore", "layers", "dump"].contains(cmd) else {
            print("usage: PadPal [edit | inspect <file> | status working|waiting|done|clear | backup [file] | setup [layer] | restore <file> | layers [backup] | dump]")
            return 2
        }
        let pad = PadLink()
        _ = Unmanaged.passRetained(pad)   // an active HID manager must never be released
        pad.start()
        guard pad.waitConnected() else { print("Pad not found."); return 1 }
        switch cmd {
        case "backup":
            guard let url = PadSetup.saveBackup(pad, to: args.first.map { URL(fileURLWithPath: $0) }) else { print("Backup failed."); return 1 }
            print("Saved \(url.path)")
        case "setup":
            let layer = args.first.flatMap(Int.init) ?? Config.load().0.layer
            guard let count = pad.layerCount() else { print("Couldn't read the pad."); return 1 }
            guard (0..<count).contains(layer), args.first == nil || Int(args[0]) != nil else {
                print("setup needs a layer from 0 to \(count - 1) (0 is the pad's first layer)"); return 2
            }
            let result = PadSetup.install(pad, layer: layer)
            print(result.text)
            if !result.ok { return 1 }
        case "restore":
            guard let path = args.first else { print("restore needs a backup file"); return 2 }
            print(PadSetup.restore(pad, from: URL(fileURLWithPath: path)))
        case "layers":
            guard let b = pad.backup() else { print("Read failed."); return 1 }
            printLayers(b)
        default:
            guard let b = pad.backup() else { print("Read failed."); return 1 }
            for (i, layer) in b.keymap.enumerated() {
                print("layer \(i):", layer.map { String(format: "%04x", $0) }.joined(separator: " "),
                      "| encoders:", b.encoders[i].map { $0.map { String(format: "%04x", $0) }.joined(separator: "/") }.joined(separator: " "))
            }
            print("key light:", b.keyLight.map { "\($0)" } ?? "?", "| underglow:", b.glowLight.map { "\($0)" } ?? "?")
        }
        return 0
    }

    /// Lists each layer of a pad reading and what PadPal could bring in from it.
    static func printLayers(_ b: PadBackup) {
        for (i, layer) in b.layers.enumerated() {
            print("Layer \(i + 1) · \(layer.summary)")
            guard !layer.isPadPal, let made = PadTranslate.layout(from: b, layer: i) else { continue }
            for slot in PadInput.all {
                guard let x = made.profile.bindings[slot] else { continue }
                var what = ""
                if let steps = x.steps { what = "macro: " + steps.map(\.fullText).joined(separator: ", then ") }
                else if let k = x.keys { what = k }
                else if let m = x.media { what = m }
                else if let t = x.text { what = "type “\(t)”" }
                else if let n = x.scroll { what = "scroll \(n)" }
                print("    \(slot.padding(toLength: 13, withPad: " ", startingAt: 0)) \(x.label)  [\(what)]")
            }
            if made.skipped > 0 { print("    \(made.skipped) key\(made.skipped == 1 ? "" : "s") can't be carried over") }
        }
    }
}
