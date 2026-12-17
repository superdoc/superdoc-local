import AppKit

let app = NSApplication.shared
let workspace = Workspace()
app.delegate = workspace
app.setActivationPolicy(.regular)
app.run()
