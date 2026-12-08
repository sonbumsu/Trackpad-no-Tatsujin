import AppKit

/// 등대(Lighthouse) 연동: 새 버전 알림 · 크래시 수집 · 익명 사용 통계.
/// SDK 소스는 Vendor/LighthouseSDK (Tools/update-lighthouse.sh 로 복사). 무엇을 보내는지는 README의 "새 버전 알림과 익명 사용 통계".
///
/// 연주를 방해하지 않도록, 실행할 때는 조용히 확인해서 앱 메뉴에만 보여 준다.
/// 알림창은 사용자가 메뉴를 골랐을 때만 띄운다.
enum Updates {
    /// 수집용 키는 앱 안에 들어가는 값이라 비밀이 아니다 (앱 구분과 요청 수 제한용).
    static let configuration = Lighthouse.Configuration(
        endpoint: URL(string: "https://deungdae-server-latest.onrender.com")!,
        ingestKey: "lh_c9a3a734d768696b3872c5087d1ac3a34221b03ca7ad8342"
    )

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }

    static func start() {
        do {
            try Lighthouse.start(configuration)
        } catch {
            NSLog("Lighthouse 설정 오류: \(error)")
        }
    }

    /// 새 버전 정보 창. "내려받기"를 누르면 내려받기 주소를 연다.
    static func presentNewVersion(_ release: ReleaseInfo) {
        let alert = NSAlert()
        alert.messageText = "트랙패드의 달인 \(release.version)이 나왔어요"
        var text = "지금 버전: \(currentVersion)"
        if let notes = release.notes, !notes.isEmpty { text += "\n\n\(notes)" }
        alert.informativeText = text
        alert.addButton(withTitle: "내려받기")
        alert.addButton(withTitle: "나중에")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(release.downloadURL)
        }
    }

    static func presentUpToDate() {
        let alert = NSAlert()
        alert.messageText = "최신 버전이에요"
        alert.informativeText = "트랙패드의 달인 \(currentVersion)"
        alert.runModal()
    }

    static func presentCheckFailed(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "새 버전을 확인하지 못했어요"
        alert.informativeText = "잠시 뒤에 다시 시도해 주세요. 서버가 쉬고 있었다면 깨어나는 데 30초쯤 걸려요.\n(\(error.localizedDescription))"
        alert.runModal()
    }
}
