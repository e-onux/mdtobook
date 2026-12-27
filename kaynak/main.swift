import AppKit

let uygulama = NSApplication.shared
let temsilci = MainActor.assumeIsolated { Uygulama() }
uygulama.delegate = temsilci
uygulama.setActivationPolicy(.regular)
uygulama.run()
