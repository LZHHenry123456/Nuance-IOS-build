import UIKit
import WebKit

final class SettingsViewController: UITableViewController {

    var onClose: (() -> Void)?

    private struct Row {
        let title: String
        let detail: String?
        let check: Bool
        let action: () -> Void
    }

    private var sections: [(String, [Row])] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L("设置", "Settings")
        view.backgroundColor = UIColor(white: 0.07, alpha: 1)
        tableView.backgroundColor = UIColor(white: 0.07, alpha: 1)
        tableView.separatorColor = UIColor(white: 1, alpha: 0.08)
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: L("完成", "Done"), style: .done, target: self, action: #selector(close))
        buildSections()
    }

    @objc private func close() {
        onClose?()
        dismiss(animated: true)
    }

    private func reload() {
        buildSections()
        tableView.reloadData()
    }

    private func buildSections() {
        var all: [(String, [Row])] = []

        all.append((L("语言", "Language"), [
            Row(title: L("跟随系统", "Follow system"), detail: nil, check: Prefs.lang == "auto") {
                Prefs.lang = "auto"; self.reload()
            },
            Row(title: "简体中文", detail: nil, check: Prefs.lang == "zh") {
                Prefs.lang = "zh"; self.reload()
            },
            Row(title: "English", detail: nil, check: Prefs.lang == "en") {
                Prefs.lang = "en"; self.reload()
            }
        ]))

        all.append((L("网页汉化", "Website translation"), [
            Row(title: L("汉化网站界面", "Translate website UI"),
                detail: L("把英文界面显示为中文", "Show English interface text in Chinese"),
                check: Prefs.translateWeb) {
                Prefs.translateWeb.toggle(); self.reload()
            }
        ]))

        let capNames = [L("关闭", "Off"), L("仅英文", "English only"), L("仅中文", "Chinese only"), L("双语", "Bilingual")]
        all.append((L("字幕", "Subtitles"), capNames.enumerated().map { idx, name in
            Row(title: name, detail: nil, check: Prefs.captionMode == idx) {
                Prefs.captionMode = idx; self.reload()
            }
        }))

        let sizeNames = [L("小", "Small"), L("中", "Medium"), L("大", "Large")]
        all.append((L("字幕字号", "Subtitle size"), sizeNames.enumerated().map { idx, name in
            Row(title: name, detail: nil, check: Prefs.captionSize == idx) {
                Prefs.captionSize = idx; self.reload()
            }
        }))

        all.append((L("翻译通道", "Translation channel"), [
            Row(title: L("关闭", "Disabled"),
                detail: L("中文字幕需要翻译服务，未配置前不会发送任何内容",
                          "Chinese subtitles need a translation service"),
                check: Prefs.transProvider == 0) { Prefs.transProvider = 0; self.reload() },
            Row(title: "OpenAI 兼容", detail: Prefs.transURL.isEmpty ? L("未设置", "not set") : Prefs.transURL,
                check: Prefs.transProvider == 1) { Prefs.transProvider = 1; self.reload() },
            Row(title: "LibreTranslate", detail: nil, check: Prefs.transProvider == 2) {
                Prefs.transProvider = 2; self.reload()
            },
            Row(title: L("接口地址", "Endpoint URL"), detail: Prefs.transURL, check: false) {
                self.edit(L("接口地址", "Endpoint URL"), value: Prefs.transURL, secure: false) { Prefs.transURL = $0 }
            },
            Row(title: L("API 密钥", "API key"),
                detail: Prefs.transKey.isEmpty ? L("未设置", "not set") : "••••••", check: false) {
                self.edit(L("API 密钥", "API key"), value: Prefs.transKey, secure: true) { Prefs.transKey = $0 }
            },
            Row(title: L("模型名称", "Model name"), detail: Prefs.transModel, check: false) {
                self.edit(L("模型名称", "Model name"), value: Prefs.transModel, secure: false) { Prefs.transModel = $0 }
            },
            Row(title: L("测试翻译", "Test translation"), detail: nil, check: false) {
                self.testTranslation()
            }
        ]))

        all.append((L("其他", "Other"), [
            Row(title: L("清除缓存与 Cookie", "Clear cache & cookies"), detail: nil, check: false) {
                self.clearCache()
            },
            Row(title: L("版本", "Version"),
                detail: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, check: false) {}
        ]))

        sections = all
    }

    private func edit(_ title: String, value: String, secure: Bool, save: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.text = value
            tf.isSecureTextEntry = secure
            tf.autocapitalizationType = .none
            tf.autocorrectionType = .no
            tf.keyboardType = .URL
        }
        alert.addAction(UIAlertAction(title: L("取消", "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: L("保存", "Save"), style: .default) { _ in
            save(alert.textFields?.first?.text ?? "")
            self.reload()
        })
        present(alert, animated: true)
    }

    private func testTranslation() {
        guard Prefs.transReady else {
            let a = UIAlertController(title: nil,
                                      message: L("请先填写接口地址并选择通道", "Set an endpoint first"),
                                      preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default))
            present(a, animated: true)
            return
        }
        let probe = "Hello, can you hear me?"
        Translator.shared.translate(probe) { result in
            let msg = result ?? L("失败，请检查地址、密钥和网络", "Failed. Check URL, key and network.")
            let a = UIAlertController(title: L("测试结果", "Test result"), message: msg, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default))
            self.present(a, animated: true)
        }
    }

    private func clearCache() {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.removeData(ofTypes: types, modifiedSince: .distantPast) {
            DispatchQueue.main.async {
                let a = UIAlertController(title: nil, message: L("已清除", "Cleared"),
                                          preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "OK", style: .default))
                self.present(a, animated: true)
            }
        }
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int {
        return sections.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sections[section].1.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return sections[section].0
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "c", for: indexPath)
        let row = sections[indexPath.section].1[indexPath.row]
        var config = cell.defaultContentConfiguration()
        config.text = row.title
        config.secondaryText = row.detail
        config.textProperties.color = .white
        config.secondaryTextProperties.color = UIColor(white: 1, alpha: 0.45)
        config.secondaryTextProperties.font = .systemFont(ofSize: 12)
        cell.contentConfiguration = config
        cell.backgroundColor = UIColor(white: 0.11, alpha: 1)
        cell.accessoryType = row.check ? .checkmark : .none
        cell.tintColor = UIColor(red: 0.486, green: 0.361, blue: 1, alpha: 1)
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        sections[indexPath.section].1[indexPath.row].action()
    }

    override func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.textColor = UIColor(white: 1, alpha: 0.45)
            header.textLabel?.font = .systemFont(ofSize: 12, weight: .medium)
        }
    }
}