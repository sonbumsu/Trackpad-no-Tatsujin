import AppKit
import SpriteKit

/// 화면 전환과 공용 서비스
final class AppContext {
    let view: GameView
    let audio = AudioService()
    let settings = Settings.shared
    let records = RecordStore(url: SongLibrary.supportFolder.appendingPathComponent("records.json"))
    private(set) var library: [SongEntry] = []

    init(view: GameView) {
        self.view = view
        view.onHit = { [unowned self] hit in
            self.audio.play(hit.type == .don ? .don : .ka)
        }
        view.onDropFiles = { [unowned self] urls in self.importSongs(urls) }
        reloadLibrary()
    }

    func reloadLibrary() { library = SongLibrary.load() }

    /// 곡을 가져온다. 연주 중에는 받지 않는다.
    func importSongs(_ urls: [URL]) {
        guard !(view.scene is GameScene), !(view.scene is ImportScene) else { return }
        present(ImportScene(app: self, urls: urls))
    }

    /// 파일 선택 창을 띄운다. 그동안은 커서 고정을 푼다.
    func chooseSongFiles() {
        let wasLocked = view.cursorLocked
        view.setCursorLocked(false)
        let panel = NSOpenPanel()
        panel.message = "음악 파일(mp3, m4a, wav…)을 고르면 채보를 자동으로 만들어요. TJA나 곡 폴더도 돼요."
        panel.prompt = "추가"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        let response = panel.runModal()
        if wasLocked { view.setCursorLocked(true) }
        if response == .OK, !panel.urls.isEmpty { importSongs(panel.urls) }
    }

    /// 이전 장면의 음악은 여기서 끈다. 장면의 willMove(from:)는 전환이 끝난 뒤에 불려서
    /// 거기서 끄면 새 장면이 막 시작한 음악까지 꺼진다.
    func present(_ scene: BaseScene) {
        audio.stop()
        view.receiver = scene
        view.presentScene(scene, transition: .crossFade(withDuration: 0.2))
    }

    /// 곡 음악을 준비한다. 실패하면 이유를 돌려준다.
    func loadAudio(for entry: SongEntry) -> String? {
        switch entry.audio {
        case let .demo(song):
            audio.load(samples: DemoAudioCache.samples(for: song))
            return nil
        case let .file(url):
            guard let url else { return "음악 파일을 찾을 수 없어요 (WAVE: \(entry.info.wave ?? "없음"))" }
            do {
                try audio.load(url: url)
                return nil
            } catch {
                return "음악 파일을 열 수 없어요: \(url.lastPathComponent)\n(ogg는 지원되지 않을 수 있어요. mp3/m4a/wav로 바꿔 주세요)"
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var window: NSWindow!
    private var view: GameView!
    private var context: AppContext!
    private var wantsCursorLock = true
    /// 실행할 때 조용히 확인해서 찾은 새 버전 (있으면 앱 메뉴 맨 위에 보여 준다)
    private var availableRelease: ReleaseInfo?
    private let newVersionItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let newVersionSeparator = NSMenuItem.separator()
    private let statsItem = NSMenuItem(title: "익명 사용 통계 보내기", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        DemoAudioCache.prewarm()
        buildMenu()

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "트랙패드의 달인"
        window.contentAspectRatio = NSSize(width: 16, height: 9)
        window.collectionBehavior = [.fullScreenPrimary]
        window.delegate = self
        window.center()

        view = GameView(frame: window.contentLayoutRect)
        view.preferredFramesPerSecond = 120
        view.ignoresSiblingOrder = true
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)

        context = AppContext(view: view)
        context.present(TitleScene(app: context))
        NSApp.activate(ignoringOtherApps: true)

        // 등대: 실행 기록·크래시 수집을 시작하고, 새 버전이 있는지 조용히 확인한다 (알림창은 띄우지 않음).
        Updates.start()
        Task { @MainActor [weak self] in
            self?.availableRelease = try? await Lighthouse.checkForUpdate()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidBecomeActive(_ notification: Notification) { relockCursor() }
    func applicationWillResignActive(_ notification: Notification) { view?.setCursorLocked(false) }
    func applicationWillTerminate(_ notification: Notification) { view?.setCursorLocked(false) }
    func windowDidResize(_ notification: Notification) { relockCursor() }
    func windowDidEnterFullScreen(_ notification: Notification) { relockCursor() }
    func windowDidExitFullScreen(_ notification: Notification) { relockCursor() }

    private func relockCursor() {
        guard wantsCursorLock, NSApp.isActive else { return }
        view?.setCursorLocked(true)
    }

    @objc private func addSongs() {
        context.chooseSongFiles()
    }

    @objc private func toggleCursorLock() {
        wantsCursorLock.toggle()
        wantsCursorLock ? relockCursor() : view.setCursorLocked(false)
    }

    @objc private func toggleCollection() { Lighthouse.isCollectionEnabled.toggle() }

    @objc private func showAvailableRelease() {
        guard let release = availableRelease else { return }
        withCursorUnlocked { Updates.presentNewVersion(release) }
    }

    @objc private func checkForUpdates() {
        Task { @MainActor [weak self] in
            do {
                let release = try await Lighthouse.checkForUpdate()
                self?.availableRelease = release
                self?.withCursorUnlocked {
                    if let release { Updates.presentNewVersion(release) } else { Updates.presentUpToDate() }
                }
            } catch {
                self?.withCursorUnlocked { Updates.presentCheckFailed(error) }
            }
        }
    }

    /// 알림창을 띄우는 동안은 커서 고정을 푼다 (음악 추가 창과 같은 방식).
    private func withCursorUnlocked(_ body: () -> Void) {
        let wasLocked = view.cursorLocked
        view.setCursorLocked(false)
        body()
        if wasLocked { view.setCursorLocked(true) }
    }

    // 앱 메뉴를 열 때마다 새 버전 항목과 통계 스위치를 최신 상태로
    func menuNeedsUpdate(_ menu: NSMenu) {
        if let release = availableRelease {
            newVersionItem.title = "⬆️ 새 버전 \(release.version) 내려받기…"
            newVersionItem.isHidden = false
            newVersionSeparator.isHidden = false
        } else {
            newVersionItem.isHidden = true
            newVersionSeparator.isHidden = true
        }
        statsItem.state = Lighthouse.isCollectionEnabled ? .on : .off
    }

    private func buildMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.delegate = self
        newVersionItem.action = #selector(showAvailableRelease)
        newVersionItem.target = self
        newVersionItem.isHidden = true
        newVersionSeparator.isHidden = true
        appMenu.addItem(newVersionItem)
        appMenu.addItem(newVersionSeparator)
        appMenu.addItem(withTitle: "음악 추가…", action: #selector(addSongs), keyEquivalent: "o").target = self
        appMenu.addItem(withTitle: "커서 고정 켜기/끄기", action: #selector(toggleCursorLock), keyEquivalent: "l").target = self
        appMenu.addItem(withTitle: "전체 화면", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "업데이트 확인…", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        statsItem.action = #selector(toggleCollection)
        statsItem.target = self
        statsItem.toolTip = "실행 기록과 크래시 정보를 익명으로 보내 트랙패드의 달인을 고치는 데 써요. 끄면 쌓인 기록도 지워요."
        appMenu.addItem(statsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "트랙패드의 달인 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = main
    }
}
