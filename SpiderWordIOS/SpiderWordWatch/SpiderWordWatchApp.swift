import SwiftUI

@main
struct SpiderWordWatchApp: App {
    var body: some Scene {
        WindowGroup {
#if DEBUG
            // The full-screen experiment stays in developer builds.
            WatchLibraryLoader()
                ._statusBarHidden(true)
#else
            WatchLibraryLoader()
#endif
        }
    }
}

private struct WatchLibraryLoader: View {
    @AppStorage("watch.isDark") private var isDark = false
    @State private var library: WatchLibrary?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        let palette = WatchPalette(isDark: isDark)
        Group {
            if let library {
                WatchExplorerView(library: library, isDark: $isDark)
            } else {
                ZStack {
                    palette.paper.ignoresSafeArea()
                    if failed {
                        VStack(spacing: 10) {
                            Text("无法读取离线词库")
                            Button("重新载入") { attempt += 1 }
                        }
                        .multilineTextAlignment(.center)
                    } else {
                        ProgressView("正在打开词库")
                            .tint(palette.accent)
                    }
                }
                .foregroundStyle(palette.ink)
            }
        }
        .preferredColorScheme(isDark ? .dark : .light)
        .task(id: attempt) {
            guard library == nil else { return }
            failed = false
            do {
                let loaded = try await Task.detached(priority: .userInitiated) { try WatchLibrary.load() }.value
                try Task.checkCancellation()
                library = loaded
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}
