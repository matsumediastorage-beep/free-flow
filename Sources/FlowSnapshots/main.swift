import AppKit

@testable import FlowPreviews

// swift run FlowSnapshots [folder]
//
// Draws every screen in the catalog from made-up data: <folder>/<name>.png in a
// Dark process and <folder>/light/<name>.png in a Light one. The two should
// look the same, because the app is always dark.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let folder = CommandLine.arguments.dropFirst().first ?? "build/snapshots"
let iconPath = "Resources/AppIcon.icns"

guard let icon = NSImage(contentsOfFile: iconPath) else {
    fail("\(iconPath) is missing. Run this from the top folder of the repository.")
}

let darkFolder = URL(fileURLWithPath: folder, isDirectory: true)
let lightFolder = darkFolder.appendingPathComponent("light", isDirectory: true)
var written = 0

for snapshot in SnapshotCatalog.all(icon: icon) {
    for (process, destination) in [
        (ProcessAppearance.dark, darkFolder), (.light, lightFolder),
    ] {
        let rep = ViewRenderer.bitmap(snapshot.view, size: snapshot.size, process: process)
        do {
            try ViewRenderer.writePNG(
                rep, to: destination.appendingPathComponent("\(snapshot.name).png"))
        } catch {
            fail("Could not write \(snapshot.name).png: \(error.localizedDescription)")
        }
        written += 1
    }
}

print("wrote \(written) images to \(folder)")
