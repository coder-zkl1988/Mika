// Standalone, disposable PC-09 destination. No networking, account access or persisted text.
import UIKit

#if !MIKA_STANDALONE_BOARD
@main
final class Fixture: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = ProbePage()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}

#endif

private final class Input: UITextField {
    override var textInputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.first { $0.primaryLanguage == "zh-Hans" } ?? super.textInputMode
    }
    override var textInputContextIdentifier: String? { "pc09-temporary-input" }
}

final class ProbePage: UIViewController, UIScrollViewDelegate {
    private let header = UILabel()
    private let state = UILabel()
    private let button = UIButton(type: .system)
    private let field = Input()
    private let table = UIScrollView()
    private let stack = UIStackView()
    private var hits = 0
    private var didScroll = false
    private var live = true
    private let token = ProcessInfo.processInfo.environment["MIKA_QA_NONCE"] ?? ""

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        header.text = "MIKA  " + token
        header.font = .monospacedSystemFont(ofSize: 27, weight: .bold)
        state.font = .monospacedSystemFont(ofSize: 19, weight: .semibold)
        for item in [header, state] { item.textAlignment = .center; item.adjustsFontSizeToFitWidth = true }
        button.configuration = .filled()
        button.configuration?.title = "Test tap"
        button.configuration?.baseBackgroundColor = UIColor(red: 0.12, green: 0.31, blue: 0.83, alpha: 1)
        button.addTarget(self, action: #selector(tapped), for: .touchUpInside)
        field.borderStyle = .roundedRect
        // Commit the fixture's focus state after UIKit finishes processing the editing event.
        field.addTarget(self, action: #selector(didBeginEditing), for: .editingDidBegin)
        let secure = ProcessInfo.processInfo.environment["MIKA_QA_SECURE"] == "1"
        field.isSecureTextEntry = secure
        field.placeholder = secure ? "Protected field" : "Test input"
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.font = .systemFont(ofSize: 23, weight: .medium)
        field.addTarget(self, action: #selector(refresh), for: [.editingChanged, .editingDidEnd])
        table.delegate = self
        table.alwaysBounceVertical = true
        table.layer.cornerRadius = 14
        table.backgroundColor = .secondarySystemBackground
        let rows = UIStackView()
        rows.axis = .vertical
        rows.translatesAutoresizingMaskIntoConstraints = false
        for index in 1...36 {
            let row = UILabel()
            row.text = String(format: "Row %03d", index)
            row.font = .monospacedSystemFont(ofSize: 21, weight: .medium)
            row.textAlignment = .center
            row.heightAnchor.constraint(equalToConstant: 62).isActive = true
            rows.addArrangedSubview(row)
        }
        table.addSubview(rows)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        for item in [header, state, button, field, table] { stack.addArrangedSubview(item) }
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        let content = table.contentLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -14),
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -22),
            header.heightAnchor.constraint(equalToConstant: 42), state.heightAnchor.constraint(equalToConstant: 28),
            button.heightAnchor.constraint(equalToConstant: 54), field.heightAnchor.constraint(equalToConstant: 54),
            rows.topAnchor.constraint(equalTo: content.topAnchor), rows.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            rows.leadingAnchor.constraint(equalTo: content.leadingAnchor), rows.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            rows.widthAnchor.constraint(equalTo: table.frameLayoutGuide.widthAnchor)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(invalidate), name: UIApplication.willResignActiveNotification, object: nil)
        refresh()
    }

    @objc private func invalidate() {
        live = false
        header.text = "Session ended"
        field.text = nil
        field.resignFirstResponder()
        refresh()
    }

    @objc private func didBeginEditing() {
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    @objc private func tapped() { hits += 1; refresh() }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView.contentOffset.y > 80 && !didScroll { didScroll = true; refresh() }
    }

    @objc private func refresh() {
        let enabled = live && token.utf8.count == 6 && token.allSatisfy(\.isNumber)
        button.isEnabled = enabled
        table.isScrollEnabled = enabled && hits == 1
        field.isEnabled = enabled && (field.isSecureTextEntry || (hits == 1 && didScroll))
        let value = field.text ?? ""
        let text = value == "你好" && field.markedTextRange == nil ? "MATCH" : (field.isFirstResponder ? "EDIT" : "IDLE")
        state.text = "TAP \(hits)   LIST \(didScroll ? 1 : 0)   \(text)"
    }
}
