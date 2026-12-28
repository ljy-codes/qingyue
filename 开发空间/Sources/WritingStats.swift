import AppKit
import Foundation

struct ChapterWordStat: Equatable {
    let title: String
    let level: Int
    let sourceOffset: Int
    let words: Int
}

enum WritingStatsCalculator {
    static func wordCount(of text: String) -> Int {
        guard !text.isEmpty else { return 0 }
        var words = 0
        var inLatinWord = false
        for u in text.utf16 {
            let isCJK = (0x4E00...0x9FFF).contains(u) || (0x3400...0x4DBF).contains(u)
                || (0x3040...0x30FF).contains(u) || (0xAC00...0xD7AF).contains(u)
            if isCJK {
                words += 1
                inLatinWord = false
            } else {
                let isWord = (48...57).contains(u) || (65...90).contains(u) || (97...122).contains(u)
                    || (0x00C0...0x024F).contains(u) || u == 95 || u == 39
                if isWord {
                    if !inLatinWord { words += 1; inLatinWord = true }
                } else {
                    inLatinWord = false
                }
            }
        }
        return words
    }

    static func chapterBreakdown(text: String, kind: TextKind) -> [ChapterWordStat] {
        let ns = text as NSString
        guard ns.length > 0 else { return [] }
        var headings: [(title: String, level: Int, offset: Int)] = []
        if kind == .markdown {
            for entry in TextFeatures.headingEntries(text).prefix(500) {
                headings.append((entry.title, entry.level, entry.range.location))
            }
        } else if kind == .plain {
            let chapterRegex = try? NSRegularExpression(
                pattern: #"^\s*(?:第[〇零一二三四五六七八九十百千万两0-9]+[章节回卷部篇](?:[\s:：、·\-—].*)?|(?:Chapter|Part)\s+[0-9IVXLCDM]+(?:\b.*)?)\s*$"#,
                options: [.caseInsensitive]
            )
            let rawLines = text.components(separatedBy: "\n")
            let outline = PlainHeading.scan(rawLines)
            var loc = 0
            var lineIndex = 0
            while loc < ns.length && headings.count < 500 {
                let lineRange = ns.lineRange(for: NSRange(location: loc, length: 0))
                let rawLine = ns.substring(with: lineRange).trimmingCharacters(in: .newlines)
                if let h = outline[lineIndex] {
                    headings.append((h.formatted(width: 2), min(6, max(1, h.level)), lineRange.location))
                } else if let re = chapterRegex,
                          re.firstMatch(in: rawLine, range: NSRange(location: 0, length: (rawLine as NSString).length)) != nil {
                    let trimmed = String(rawLine.trimmingCharacters(in: .whitespaces).prefix(120))
                    let level = (trimmed.contains("卷") || trimmed.contains("部") || trimmed.contains("篇") || trimmed.lowercased().hasPrefix("part")) ? 1 : (trimmed.contains("节") ? 3 : 2)
                    headings.append((trimmed, level, lineRange.location))
                }
                loc = NSMaxRange(lineRange)
                lineIndex += 1
            }
        }
        guard !headings.isEmpty else {
            return [ChapterWordStat(title: "全文", level: 1, sourceOffset: 0, words: wordCount(of: text))]
        }
        var results: [ChapterWordStat] = []
        if headings[0].offset > 0 {
            let preface = ns.substring(with: NSRange(location: 0, length: headings[0].offset))
            let count = wordCount(of: preface)
            if count > 0 {
                results.append(ChapterWordStat(title: "开头 / 前言", level: 1, sourceOffset: 0, words: count))
            }
        }
        for i in headings.indices {
            let start = headings[i].offset
            let end = i + 1 < headings.count ? headings[i + 1].offset : ns.length
            let slice = ns.substring(with: NSRange(location: start, length: max(0, end - start)))
            results.append(ChapterWordStat(title: headings[i].title, level: headings[i].level, sourceOffset: start, words: wordCount(of: slice)))
        }
        return results
    }
}

final class WritingStatsStore {
    private let defaults: UserDefaults
    private static let dailyKey = "qingyue.writingDailyWords"
    private static let goalKey = "qingyue.writingDailyGoal"
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var dailyGoal: Int {
        get {
            let stored = defaults.integer(forKey: Self.goalKey)
            return stored > 0 ? stored : 2000
        }
        set {
            let clamped = min(500_000, max(100, newValue))
            defaults.set(clamped, forKey: Self.goalKey)
        }
    }

    func todayKey(date: Date = Date()) -> String {
        Self.dayFormatter.string(from: date)
    }

    func todayWords(date: Date = Date()) -> Int {
        let map = defaults.dictionary(forKey: Self.dailyKey) as? [String: Int] ?? [:]
        return max(0, map[todayKey(date: date)] ?? 0)
    }

    func recordWrittenDelta(_ delta: Int, date: Date = Date()) {
        guard delta > 0 else { return }
        var map = defaults.dictionary(forKey: Self.dailyKey) as? [String: Int] ?? [:]
        let key = todayKey(date: date)
        map[key] = max(0, (map[key] ?? 0) + delta)
        if map.count > 60 {
            let sortedKeys = map.keys.sorted()
            for old in sortedKeys.prefix(map.count - 60) { map.removeValue(forKey: old) }
        }
        defaults.set(map, forKey: Self.dailyKey)
    }
}

final class WritingStatsWindowController: NSWindowController {
    var onGoalChanged: ((Int) -> Void)?
    var onJumpToOffset: ((Int) -> Void)?

    private let root = ColorView()
    private let titleField = NSTextField(labelWithString: "写作统计")
    private let summaryField = NSTextField(wrappingLabelWithString: "")
    private let todayField = NSTextField(labelWithString: "")
    private let goalLabel = NSTextField(labelWithString: "今日目标（字）：")
    private let goalField = NSTextField()
    private let applyGoalButton = ActionButton("更新目标", action: {})
    private let progressTrack = ColorView()
    private let progressFill = ColorView()
    private var progressFillWidth: NSLayoutConstraint!
    private let chapterHeader = NSTextField(labelWithString: "章节字数分布（点击跳转）")
    private let scroll = NSScrollView()
    private let chapterStack = FlippedStackView()
    private var theme = ReaderTheme(id: .classic, dark: true)

    init() {
        let win = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 520),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = "写作统计"
        win.minSize = NSSize(width: 380, height: 380)
        win.isReleasedWhenClosed = false
        super.init(window: win)
        buildUI()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func buildUI() {
        guard let window else { return }
        window.contentView = root
        titleField.font = .systemFont(ofSize: 17, weight: .semibold)
        summaryField.font = .systemFont(ofSize: 12.5)
        todayField.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        goalLabel.font = .systemFont(ofSize: 12)
        goalField.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        goalField.alignment = .right
        goalField.target = self
        goalField.action = #selector(commitGoal)
        goalField.setAccessibilityIdentifier("WritingStatsGoalField")
        applyGoalButton.actionHandler = { [weak self] in self?.commitGoal() }
        applyGoalButton.controlHeight = 24
        applyGoalButton.horizontalPadding = 10
        applyGoalButton.font = .systemFont(ofSize: 11.5)
        chapterHeader.font = .systemFont(ofSize: 12, weight: .semibold)

        progressTrack.radius = 4
        progressFill.radius = 4
        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        progressFill.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.addSubview(progressFill)
        progressFillWidth = progressFill.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            progressTrack.heightAnchor.constraint(equalToConstant: 8),
            progressFill.leadingAnchor.constraint(equalTo: progressTrack.leadingAnchor),
            progressFill.topAnchor.constraint(equalTo: progressTrack.topAnchor),
            progressFill.bottomAnchor.constraint(equalTo: progressTrack.bottomAnchor),
            progressFillWidth
        ])

        let goalRow = NSStackView(views: [goalLabel, goalField, applyGoalButton])
        goalRow.orientation = .horizontal; goalRow.alignment = .centerY; goalRow.spacing = 8
        goalField.widthAnchor.constraint(equalToConstant: 86).isActive = true

        scroll.contentView = FlippedClipView()
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        chapterStack.orientation = .vertical; chapterStack.alignment = .leading; chapterStack.spacing = 4
        chapterStack.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = chapterStack

        for view in [titleField, summaryField, todayField, progressTrack, goalRow, chapterHeader, scroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleField.topAnchor.constraint(equalTo: root.topAnchor, constant: 18),
            titleField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
            titleField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
            summaryField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 8),
            summaryField.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            summaryField.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            todayField.topAnchor.constraint(equalTo: summaryField.bottomAnchor, constant: 14),
            todayField.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            todayField.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            progressTrack.topAnchor.constraint(equalTo: todayField.bottomAnchor, constant: 6),
            progressTrack.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            progressTrack.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            goalRow.topAnchor.constraint(equalTo: progressTrack.bottomAnchor, constant: 10),
            goalRow.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            chapterHeader.topAnchor.constraint(equalTo: goalRow.bottomAnchor, constant: 16),
            chapterHeader.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            chapterHeader.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: chapterHeader.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            chapterStack.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            chapterStack.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            chapterStack.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
    }

    @objc private func commitGoal() {
        let digits = goalField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Int(digits), value >= 100 {
            onGoalChanged?(value)
        }
    }

    func update(documentTitle: String, totalWords: Int, selectionWords: Int, todayWords: Int, dailyGoal: Int, chapters: [ChapterWordStat], theme: ReaderTheme) {
        self.theme = theme
        window?.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua)
        root.color = theme.window
        titleField.stringValue = "写作统计 · \(documentTitle)"
        titleField.textColor = theme.text
        let minutes = totalWords == 0 ? 0 : max(1, (totalWords + 379) / 380)
        let selText = selectionWords > 0 ? "  ·  选区 \(selectionWords) 字" : ""
        summaryField.stringValue = "全文 \(totalWords) 字\(selText)  ·  预计阅读 \(minutes) 分钟"
        summaryField.textColor = theme.muted
        let pct = min(100, Int((Double(todayWords) / Double(max(1, dailyGoal)) * 100).rounded()))
        todayField.stringValue = "今日写作 \(todayWords) / \(dailyGoal) 字（\(pct)%）"
        todayField.textColor = theme.text
        goalLabel.textColor = theme.muted
        goalField.stringValue = "\(dailyGoal)"
        goalField.backgroundColor = theme.editor; goalField.textColor = theme.text
        applyGoalButton.fill = theme.panel; applyGoalButton.hoverFill = theme.hover; applyGoalButton.ink = theme.text; applyGoalButton.borderColor = theme.border
        progressTrack.color = theme.panel2; progressFill.color = theme.accent
        let trackWidth = max(200, (window?.contentView?.bounds.width ?? 460) - 36)
        progressFillWidth.constant = trackWidth * CGFloat(min(1, Double(todayWords) / Double(max(1, dailyGoal))))
        chapterHeader.textColor = theme.text

        for sub in chapterStack.arrangedSubviews { chapterStack.removeArrangedSubview(sub); sub.removeFromSuperview() }
        if chapters.isEmpty {
            let empty = NSTextField(labelWithString: "暂无文本内容")
            empty.textColor = theme.muted; empty.font = .systemFont(ofSize: 12)
            chapterStack.addArrangedSubview(empty)
        } else {
            for chapter in chapters {
                let indent = String(repeating: "  ", count: max(0, chapter.level - 1))
                let btn = ActionButton("\(indent)\(chapter.title)  （\(chapter.words) 字）") { [weak self] in
                    self?.onJumpToOffset?(chapter.sourceOffset)
                }
                btn.contentAlignment = .left
                btn.font = .systemFont(ofSize: 12, weight: chapter.level == 1 ? .medium : .regular)
                btn.controlHeight = 28; btn.horizontalPadding = 10
                btn.fill = theme.panel; btn.hoverFill = theme.hover; btn.ink = theme.text; btn.borderColor = .clear
                chapterStack.addArrangedSubview(btn)
                btn.widthAnchor.constraint(equalTo: chapterStack.widthAnchor).isActive = true
            }
        }
    }
}
