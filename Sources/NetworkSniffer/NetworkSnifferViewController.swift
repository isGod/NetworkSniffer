//
//  NetworkSnifferViewController.swift
//  NetworkSniffer
//
//  Debug panel: list, search, category filter, detail + cURL.
//

import UIKit

public final class NetworkSnifferViewController: UIViewController {
    
    private let stickyHeader = UIView()
    private let backButton = UIButton(type: .system)
    private let clearButton = UIButton(type: .system)
    private let searchField = UITextField()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private lazy var sourceControl = UISegmentedControl(items: NetworkSniffer.shared.filterTitles)
    private let captureSwitch = UISwitch()
    private let mediaSwitch = UISwitch()
    
    private var records: [NetworkSnifferRecord] = []
    private var selectedSource: NetworkSnifferRecord.Source = .all
    private var pendingReload = false
    
    public init() {
        super.init(nibName: nil, bundle: nil)
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupStickyHeader()
        setupTable()
        reloadRecords()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleUpdate),
            name: NetworkSniffer.didUpdateNotification,
            object: nil
        )
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }
    
    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        navigationController?.interactivePopGestureRecognizer?.delegate = nil
        navigationController?.interactivePopGestureRecognizer?.isEnabled = true
    }
    
    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isMovingFromParent {
            navigationController?.setNavigationBarHidden(false, animated: animated)
        }
    }
    
    private func setupStickyHeader() {
        stickyHeader.backgroundColor = .systemBackground
        stickyHeader.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stickyHeader)
        
        NetworkSnifferNavStyle.applyIconButton(
            backButton,
            systemName: "chevron.left",
            configuration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold),
            target: self,
            action: #selector(popBack)
        )
        NetworkSnifferNavStyle.applyIconButton(
            clearButton,
            systemName: "trash",
            configuration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium),
            target: self,
            action: #selector(clearLogs)
        )
        clearButton.tintColor = .systemRed
        
        configureSearchField()
        
        let searchRow = UIStackView(arrangedSubviews: [backButton, searchField, clearButton])
        searchRow.axis = .horizontal
        searchRow.alignment = .fill
        searchRow.spacing = 4
        
        sourceControl.selectedSegmentIndex = 0
        sourceControl.addTarget(self, action: #selector(sourceChanged), for: .valueChanged)
        
        NetworkSnifferNavStyle.applyCompactSwitch(captureSwitch)
        captureSwitch.isOn = NetworkSniffer.shared.isEnabled
        captureSwitch.addTarget(self, action: #selector(captureSwitchChanged), for: .valueChanged)
        
        NetworkSnifferNavStyle.applyCompactSwitch(mediaSwitch)
        mediaSwitch.isOn = NetworkSniffer.shared.showsMedia
        mediaSwitch.addTarget(self, action: #selector(mediaSwitchChanged), for: .valueChanged)
        
        let captureLabel = UILabel()
        captureLabel.text = "拦截抓包"
        captureLabel.font = .systemFont(ofSize: 13)
        captureLabel.textColor = .secondaryLabel
        
        let mediaLabel = UILabel()
        mediaLabel.text = "显示图片/视频"
        mediaLabel.font = .systemFont(ofSize: 13)
        mediaLabel.textColor = .secondaryLabel
        
        let captureRow = UIStackView(arrangedSubviews: [captureLabel, UIView(), captureSwitch])
        captureRow.axis = .horizontal
        captureRow.alignment = .center
        
        let mediaRow = UIStackView(arrangedSubviews: [mediaLabel, UIView(), mediaSwitch])
        mediaRow.axis = .horizontal
        mediaRow.alignment = .center
        
        let stack = UIStackView(arrangedSubviews: [searchRow, sourceControl, captureRow, mediaRow])
        stack.axis = .vertical
        stack.spacing = 8
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 4, left: 12, bottom: 8, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stickyHeader.addSubview(stack)
        
        NSLayoutConstraint.activate([
            stickyHeader.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stickyHeader.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stickyHeader.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.leadingAnchor.constraint(equalTo: stickyHeader.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: stickyHeader.trailingAnchor),
            stack.topAnchor.constraint(equalTo: stickyHeader.topAnchor),
            stack.bottomAnchor.constraint(equalTo: stickyHeader.bottomAnchor),
            searchRow.heightAnchor.constraint(equalToConstant: 32),
            backButton.widthAnchor.constraint(equalToConstant: 32),
            clearButton.widthAnchor.constraint(equalToConstant: 32),
            sourceControl.heightAnchor.constraint(equalToConstant: 30)
        ])
    }
    
    /// 不用 UISearchBar：系统 searchTextField 自带上下边距，难与行高对齐。
    private func configureSearchField() {
        searchField.delegate = self
        searchField.placeholder = "搜索 URL / 参数 / 响应"
        searchField.font = .systemFont(ofSize: 14)
        searchField.backgroundColor = .secondarySystemFill
        searchField.borderStyle = .none
        searchField.clipsToBounds = true
        searchField.autocapitalizationType = .none
        searchField.autocorrectionType = .no
        searchField.returnKeyType = .search
        searchField.clearButtonMode = .whileEditing
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        searchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        searchField.addTarget(self, action: #selector(searchFieldEditingChanged), for: .editingChanged)
        
        let iconConfig = UIImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let iconView = UIImageView(image: UIImage(systemName: "magnifyingglass", withConfiguration: iconConfig))
        iconView.tintColor = .secondaryLabel
        iconView.contentMode = .scaleAspectFit
        let iconWrap = UIView(frame: CGRect(x: 0, y: 0, width: 30, height: 32))
        iconView.frame = CGRect(x: 10, y: 8, width: 14, height: 16)
        iconWrap.addSubview(iconView)
        searchField.leftView = iconWrap
        searchField.leftViewMode = .always
        searchField.rightView = UIView(frame: CGRect(x: 0, y: 0, width: 8, height: 32))
        searchField.rightViewMode = .unlessEditing
    }
    
    private func setupTable() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.keyboardDismissMode = .onDrag
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 76
        tableView.tableFooterView = UIView()
        if #available(iOS 15.0, *) {
            tableView.sectionHeaderTopPadding = 0
        }
        tableView.register(NetworkSnifferCell.self, forCellReuseIdentifier: NetworkSnifferCell.reuseId)
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.topAnchor.constraint(equalTo: stickyHeader.bottomAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let radius = searchField.bounds.height / 2
        if searchField.bounds.height > 0, abs(searchField.layer.cornerRadius - radius) > 0.5 {
            searchField.layer.cornerRadius = radius
        }
    }
    
    @objc private func searchFieldEditingChanged() {
        reloadRecords()
    }
    
    @objc private func popBack() {
        navigationController?.popViewController(animated: true)
    }
    
    @objc private func handleUpdate() {
        guard !pendingReload else { return }
        pendingReload = true
        DispatchQueue.main.async { [weak self] in
            self?.pendingReload = false
            self?.reloadRecords()
        }
    }
    
    @objc private func sourceChanged() {
        let cases = NetworkSniffer.shared.filterSources
        let index = sourceControl.selectedSegmentIndex
        selectedSource = cases.indices.contains(index) ? cases[index] : .all
        reloadRecords()
    }
    
    @objc private func captureSwitchChanged() {
        NetworkSniffer.shared.isEnabled = captureSwitch.isOn
    }
    
    @objc private func mediaSwitchChanged() {
        NetworkSniffer.shared.showsMedia = mediaSwitch.isOn
        reloadRecords()
    }
    
    @objc private func clearLogs() {
        let alert = UIAlertController(title: "清空请求记录？", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "清空", style: .destructive) { _ in
            NetworkSniffer.shared.clear()
        })
        present(alert, animated: true)
    }
    
    private func reloadRecords() {
        let keyword = searchField.text ?? ""
        records = NetworkSniffer.shared.filtered(source: selectedSource, keyword: keyword)
        tableView.reloadData()
        clearButton.accessibilityValue = records.isEmpty ? nil : "\(records.count) 条"
        if records.isEmpty {
            let empty = UILabel()
            empty.text = "暂无请求\n发起网络请求后将显示在这里"
            empty.textAlignment = .center
            empty.numberOfLines = 0
            empty.textColor = .secondaryLabel
            empty.font = .systemFont(ofSize: 14)
            tableView.backgroundView = empty
        } else {
            tableView.backgroundView = nil
        }
    }
}

extension NetworkSnifferViewController: UITextFieldDelegate {
    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

extension NetworkSnifferViewController: UITableViewDataSource, UITableViewDelegate {
    
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        records.count
    }
    
    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: NetworkSnifferCell.reuseId, for: indexPath) as! NetworkSnifferCell
        cell.configure(records[indexPath.row])
        return cell
    }
    
    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let detail = NetworkSnifferDetailViewController(record: records[indexPath.row])
        navigationController?.pushViewController(detail, animated: true)
    }
}

/// Backward-compatible alias.
public typealias NetworkLogViewController = NetworkSnifferViewController

// MARK: - Cell

private final class NetworkSnifferCell: UITableViewCell {
    static let reuseId = "NetworkSnifferCell"
    
    private let methodLabel = UILabel()
    private let statusLabel = UILabel()
    private let durationLabel = UILabel()
    private let sourceBadge = UIView()
    private let sourceLabel = UILabel()
    private let pathLabel = UILabel()
    private let hostLabel = UILabel()
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        accessoryType = .disclosureIndicator
        
        methodLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .bold)
        statusLabel.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        durationLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        durationLabel.textColor = .secondaryLabel
        sourceBadge.layer.cornerRadius = 4
        sourceBadge.layer.masksToBounds = true
        sourceLabel.font = .systemFont(ofSize: 11, weight: .medium)
        sourceLabel.textAlignment = .center
        sourceLabel.translatesAutoresizingMaskIntoConstraints = false
        sourceBadge.addSubview(sourceLabel)
        pathLabel.font = .systemFont(ofSize: 14, weight: .medium)
        pathLabel.numberOfLines = 2
        hostLabel.font = .systemFont(ofSize: 12)
        hostLabel.textColor = .secondaryLabel
        hostLabel.numberOfLines = 1
        
        let top = UIStackView(arrangedSubviews: [methodLabel, statusLabel, durationLabel, UIView(), sourceBadge])
        top.axis = .horizontal
        top.alignment = .center
        top.spacing = 8
        
        let stack = UIStackView(arrangedSubviews: [top, pathLabel, hostLabel])
        stack.axis = .vertical
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
            sourceBadge.heightAnchor.constraint(equalToConstant: 20),
            sourceLabel.leadingAnchor.constraint(equalTo: sourceBadge.leadingAnchor, constant: 6),
            sourceLabel.trailingAnchor.constraint(equalTo: sourceBadge.trailingAnchor, constant: -6),
            sourceLabel.centerXAnchor.constraint(equalTo: sourceBadge.centerXAnchor),
            sourceLabel.centerYAnchor.constraint(equalTo: sourceBadge.centerYAnchor)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func configure(_ record: NetworkSnifferRecord) {
        methodLabel.text = record.method
        statusLabel.text = record.statusText
        if let duration = record.duration {
            durationLabel.text = String(format: "%.0fms", duration * 1000)
        } else {
            durationLabel.text = "…"
        }
        pathLabel.text = record.pathText
        hostLabel.text = record.hostText
        
        sourceLabel.text = record.source.badgeTitle
        applyBadgeStyle(for: record.source)
        
        if record.errorDescription != nil {
            statusLabel.textColor = .systemRed
            methodLabel.textColor = .systemRed
        } else if let code = record.statusCode {
            switch code {
            case 200..<300:
                statusLabel.textColor = .systemGreen
            case 400..<500:
                statusLabel.textColor = .systemOrange
            default:
                statusLabel.textColor = code >= 500 ? .systemRed : .secondaryLabel
            }
            methodLabel.textColor = .label
        } else {
            statusLabel.textColor = .secondaryLabel
            methodLabel.textColor = .secondaryLabel
        }
    }
    
    private func applyBadgeStyle(for source: NetworkSnifferRecord.Source) {
        if source == .other || source == .all {
            sourceBadge.backgroundColor = UIColor.systemGray.withAlphaComponent(0.18)
            sourceLabel.textColor = .secondaryLabel
            return
        }
        let palette: [(UIColor, UIColor)] = [
            (.systemBlue, UIColor.systemBlue.withAlphaComponent(0.18)),
            (.systemPurple, UIColor.systemPurple.withAlphaComponent(0.18)),
            (.systemTeal, UIColor.systemTeal.withAlphaComponent(0.18)),
            (.systemOrange, UIColor.systemOrange.withAlphaComponent(0.18)),
            (.systemIndigo, UIColor.systemIndigo.withAlphaComponent(0.18))
        ]
        var hasher = Hasher()
        hasher.combine(source.id)
        let index = abs(hasher.finalize()) % palette.count
        let pair = palette[index]
        sourceLabel.textColor = pair.0
        sourceBadge.backgroundColor = pair.1
    }
}

// MARK: - Detail

public final class NetworkSnifferDetailViewController: UIViewController {
    
    private let record: NetworkSnifferRecord
    private let navBar = UIView()
    private let backButton = UIButton(type: .system)
    private let copyButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    
    private struct Section {
        let title: String
        let body: String
    }
    
    private lazy var sections: [Section] = {
        let duration: String = {
            if let value = record.duration {
                return String(format: "%.0f ms", value * 1000)
            }
            return "进行中"
        }()
        let overview = """
        \(record.method)  \(record.statusText)  \(duration)
        \(record.url?.absoluteString ?? "(无 URL)")
        来源：\(record.source.badgeTitle)
        时间：\(Self.timeText(record.startedAt))
        大小：\(record.byteCount) 字节
        \(record.errorDescription.map { "错误：\($0)" } ?? "")
        """.trimmingCharacters(in: .whitespacesAndNewlines)
        
        return [
            Section(title: "概览", body: overview),
            Section(title: "请求头", body: Self.prettyHeaders(record.requestHeaders)),
            Section(title: "请求体", body: record.requestBody),
            Section(title: "响应头", body: Self.prettyHeaders(record.responseHeaders)),
            Section(title: "响应体", body: record.responseBody.isEmpty ? "(无 Body)" : record.responseBody),
            Section(title: "cURL", body: record.curlCommand)
        ]
    }()
    
    public init(record: NetworkSnifferRecord) {
        self.record = record
        super.init(nibName: nil, bundle: nil)
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupNavBar()
        setupTable()
    }
    
    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }
    
    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        navigationController?.interactivePopGestureRecognizer?.delegate = nil
        navigationController?.interactivePopGestureRecognizer?.isEnabled = true
    }
    
    private func setupNavBar() {
        navBar.backgroundColor = .systemBackground
        navBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(navBar)
        
        let symbol = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        NetworkSnifferNavStyle.applyIconButton(
            backButton,
            systemName: "chevron.left",
            configuration: symbol,
            target: self,
            action: #selector(popBack)
        )
        NetworkSnifferNavStyle.applyIconButton(
            copyButton,
            systemName: "doc.on.doc",
            configuration: symbol,
            target: self,
            action: #selector(copyAll)
        )
        
        titleLabel.text = record.pathText
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        
        let row = UIStackView(arrangedSubviews: [backButton, titleLabel, copyButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        navBar.addSubview(row)
        
        let separator = UIView()
        separator.backgroundColor = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        navBar.addSubview(separator)
        
        NSLayoutConstraint.activate([
            navBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            navBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            navBar.heightAnchor.constraint(equalToConstant: 52),
            row.leadingAnchor.constraint(equalTo: navBar.leadingAnchor, constant: 8),
            row.trailingAnchor.constraint(equalTo: navBar.trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: navBar.topAnchor),
            row.bottomAnchor.constraint(equalTo: navBar.bottomAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 36),
            backButton.heightAnchor.constraint(equalToConstant: 36),
            copyButton.widthAnchor.constraint(equalToConstant: 36),
            copyButton.heightAnchor.constraint(equalToConstant: 36),
            separator.leadingAnchor.constraint(equalTo: navBar.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: navBar.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: navBar.bottomAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1.0 / UIScreen.main.scale)
        ])
    }
    
    private func setupTable() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 80
        tableView.register(NetworkSnifferDetailCell.self, forCellReuseIdentifier: NetworkSnifferDetailCell.reuseId)
        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.topAnchor.constraint(equalTo: navBar.bottomAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    @objc private func popBack() {
        navigationController?.popViewController(animated: true)
    }
    
    @objc private func copyAll() {
        let text = sections.map { "### \($0.title)\n\($0.body)" }.joined(separator: "\n\n")
        UIPasteboard.general.string = text
        NetworkSnifferToast.show("已复制", from: self)
    }
    
    private static func prettyHeaders(_ headers: [String: String]) -> String {
        if headers.isEmpty { return "(无)" }
        return headers.sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value)" }
            .joined(separator: "\n")
    }
    
    private static func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: date)
    }
}

extension NetworkSnifferDetailViewController: UITableViewDataSource, UITableViewDelegate {
    
    public func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }
    
    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 1 }
    
    public func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        sections[section].title
    }
    
    public func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "点击复制"
    }
    
    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: NetworkSnifferDetailCell.reuseId, for: indexPath) as! NetworkSnifferDetailCell
        cell.configure(sections[indexPath.section].body)
        return cell
    }
    
    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        UIPasteboard.general.string = sections[indexPath.section].body
        NetworkSnifferToast.show("已复制\(sections[indexPath.section].title)", from: self)
    }
}

/// Backward-compatible alias.
public typealias NetworkLogDetailViewController = NetworkSnifferDetailViewController

private final class NetworkSnifferDetailCell: UITableViewCell {
    static let reuseId = "NetworkSnifferDetailCell"
    
    private let bodyLabel = UILabel()
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .default
        bodyLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        bodyLabel.numberOfLines = 0
        bodyLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bodyLabel)
        NSLayoutConstraint.activate([
            bodyLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            bodyLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            bodyLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            bodyLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func configure(_ text: String) {
        bodyLabel.text = text
    }
}

// MARK: - Shared

private enum NetworkSnifferNavStyle {
    static func applyIconButton(
        _ button: UIButton,
        systemName: String,
        configuration: UIImage.SymbolConfiguration,
        target: Any?,
        action: Selector
    ) {
        button.setImage(UIImage(systemName: systemName, withConfiguration: configuration), for: .normal)
        button.tintColor = .label
        button.addTarget(target, action: action, for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
    }
    
    static func applyCompactSwitch(_ control: UISwitch, scale: CGFloat = 0.78) {
        control.transform = CGAffineTransform(scaleX: scale, y: scale)
    }
}

private enum NetworkSnifferToast {
    static func show(_ message: String, from host: UIViewController) {
        let label = UILabel()
        label.text = "  \(message)  "
        label.textColor = .white
        label.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textAlignment = .center
        label.layer.cornerRadius = 16
        label.clipsToBounds = true
        label.alpha = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        guard let container = host.view else { return }
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: container.safeAreaLayoutGuide.bottomAnchor, constant: -36),
            label.heightAnchor.constraint(greaterThanOrEqualToConstant: 32)
        ])
        UIView.animate(withDuration: 0.18, animations: {
            label.alpha = 1
        }, completion: { _ in
            UIView.animate(withDuration: 0.22, delay: 0.7, options: [], animations: {
                label.alpha = 0
            }, completion: { _ in
                label.removeFromSuperview()
            })
        })
    }
}
