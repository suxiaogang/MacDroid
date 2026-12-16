import AppKit
import SwiftUI

// MARK: - 本地化

/// 可选语言。`system` 表示跟随系统；其余为 Resources 下的 .lproj 名。
/// 新增语言：加一个 case + displayName，并放入对应 .lproj 即可。
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case english = "en"
    case japanese = "ja"
    case korean = "ko"
    case german = "de"
    case french = "fr"
    case spanish = "es"

    var id: String { rawValue }

    /// 语言自称（不随界面语言变化，便于用户识别）
    var displayName: String {
        switch self {
        case .system: return L.s("language.system")
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .english: return "English"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .german: return "Deutsch"
        case .french: return "Français"
        case .spanish: return "Español"
        }
    }

    /// 从已保存的设置读取；非法值回退为跟随系统
    static var saved: AppLanguage {
        let raw = UserDefaults.standard.string(forKey: "AppLanguage") ?? AppLanguage.system.rawValue
        return AppLanguage(rawValue: raw) ?? .system
    }
}

/// 本地化文案入口。所有面向用户的字符串都经此获取，
/// 字符串表位于 Resources/<lang>.lproj/Localizable.strings。
///
/// 应用内切换语言的实现要点（macOS 的 Bundle.main 在进程启动后不会因
/// 写入 AppleLanguages 而改变）：改为直接加载目标 .lproj 子 bundle，
/// 并用与目标语言匹配的 Locale 格式化，否则 .stringsdict 复数规则会失效。
enum L {
    private static var bundle: Bundle = .main
    /// 当前界面语言对应的 Locale（跟随系统时为 .current）。
    /// 数字/字节等 Foundation 格式化必须用它，否则 app 切英文后
    /// ByteCountFormatter 仍按系统语言输出「字节」。
    private(set) static var locale: Locale = .current
    /// 切换语言时自增，供视图 id() 触发重建
    private(set) static var revision = 0

    static func apply(_ language: AppLanguage) {
        switch language {
        case .system:
            bundle = .main
            locale = .current
        default:
            if let path = Bundle.main.path(
                forResource: "Localizable", ofType: "strings",
                inDirectory: nil, forLocalization: language.rawValue),
               let b = Bundle(path: (path as NSString).deletingLastPathComponent) {
                bundle = b
                locale = Locale(identifier: language.rawValue)
            } else {
                bundle = .main
                locale = .current
            }
        }
        revision += 1
    }

    /// 取文案；缺失时回退为 key 本身，便于在界面上一眼发现漏翻
    static func s(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }

    /// 带格式符的文案（%@ / %lld）
    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: s(key), locale: locale, arguments: args)
    }
}

// MARK: - 应用入口

@main
struct MacDroidApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                // 语言切换后强制重建整棵视图树，使已渲染文案重新取值
                .id(model.languageRevision)
        }
        .defaultSize(width: 920, height: 600)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(L.s("menu.about")) { AboutPanel.show() }
            }
            // 单窗口工具，不需要“新建窗口”
            CommandGroup(replacing: .newItem) {}
            // 不声明 Settings 场景：菜单里就不会出现“设置…”入口，
            // 设置入口只放在主界面（齿轮按钮 + adb 胶囊），不在应用菜单里保留
            CommandGroup(after: .toolbar) {
                Button(model.showHiddenFiles ? L.s("menu.hideHidden") : L.s("menu.showHidden")) {
                    model.toggleHiddenFiles()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])
            }
        }
    }
}

/// 设置独立窗口：由主界面齿轮按钮/adb 胶囊唤起，单例复用
enum SettingsWindow {
    private static var window: NSWindow?
    private static var langObserver: NSObjectProtocol?

    static func show(model: AppModel) {
        if let w = window {
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            return
        }
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false)
        w.title = L.s("settings.title")
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: SettingsView(model: model))
        w.center()
        window = w
        // 窗口标题由 AppKit 持有，切换语言后需同步刷新
        langObserver = NotificationCenter.default.addObserver(
            forName: .macDroidLanguageChanged, object: nil, queue: .main
        ) { _ in
            window?.title = L.s("settings.title")
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
}

extension Notification.Name {
    static let macDroidLanguageChanged = Notification.Name("MacDroidLanguageChanged")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        // 启动时应用已保存的语言偏好
        L.apply(AppLanguage.saved)
        AppModel.shared.languageRevision = L.revision
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}

// MARK: - 关于面板

enum AboutPanel {
    static func show() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "MacDroid"
        alert.informativeText = L.f("about.versionFormat", version)
        alert.addButton(withTitle: L.s("action.ok"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

// MARK: - 文件模型与展示

struct FileEntry: Identifiable, Hashable {
    let name: String
    let isDirectory: Bool
    let isSymlink: Bool
    let size: Int64?
    /// ls 只给到分钟；列目录后由批量 stat 回填秒级精度（stat 不可用时保留分钟值）
    var modified: Date?
    /// macOS 的 hidden 标记（如 ~/Library）；点开头条目另行判断
    var isHiddenFlag = false

    var id: String { name }
}

// MARK: - 存储空间与设备信息

/// 卷/分区的容量信息（字节）
struct StorageInfo: Equatable {
    let total: Int64
    let used: Int64
    let available: Int64
    /// 卷名（Mac）或挂载点（设备）
    let label: String?

    var usedFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(used) / Double(total)))
    }
}

/// Android 设备概况。字段按需取，取不到则为 nil（不同 ROM 差异较大）
struct AndroidDeviceInfo: Equatable {
    var brand: String?
    var model: String?
    var androidVersion: String?
    var sdkLevel: String?
    var abi: String?
    var batteryLevel: Int?
    var batteryCharging: Bool?
    var kernelVersion: String?  // Linux 内核版本
    var processor: String?      // 处理器型号（SoC 名，如 "Qualcomm SM8250" / "Kirin 9000"）
    var memoryTotalMB: Int64?   // 物理内存总量（MB）
    var uptimeSeconds: Int64?   // 设备运行时长（秒）

    /// 「品牌 型号」，去重（部分 ROM 的 model 已含品牌）
    var nameText: String? {
        let b = brand?.trimmingCharacters(in: .whitespaces) ?? ""
        let m = model?.trimmingCharacters(in: .whitespaces) ?? ""
        if b.isEmpty { return m.isEmpty ? nil : m }
        if m.isEmpty { return b }
        return m.lowercased().hasPrefix(b.lowercased()) ? m : "\(b) \(m)"
    }

    var systemText: String? {
        guard let v = androidVersion, !v.isEmpty else { return nil }
        // 保持与 Mac 栏「macOS x.x」相同的简洁风格，不带 API 号
        return "Android \(v)"
    }

    /// 内存描述：如 "3 GB"
    var memoryText: String? {
        guard let mb = memoryTotalMB, mb > 0 else { return nil }
        if mb >= 1024 {
            return String(format: "%.1f GB", Double(mb) / 1024.0)
        }
        return "\(mb) MB"
    }

    /// 运行时长描述：如 "1d 2h" / "3h 20m"
    var uptimeText: String? {
        guard let s = uptimeSeconds, s > 60 else { return nil }
        let total = Int(s)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }
}

/// 字节数格式化（与文件列表口径一致）。
/// ByteCountFormatter 无公开 locale 属性（跟随系统语言），app 内切语言
/// （如系统中文 + 界面英文）时会残留「字节」等系统语言单位。
/// 方案：弃用 ByteCountFormatter，按界面语言选单位词 +
/// NumberFormatter（显式 locale）拼装，8 种语言输出完全受控；
/// 阈值与舍入对齐 ByteCountFormatter .file 口径（1000 进制，<10 保留 1 位小数）。
func storageSizeText(_ bytes: Int64) -> String {
    let lang = L.locale.identifier
    // 单位词表：bytes / KB / MB / GB / TB（各语言界面惯用写法）
    let units: [String]
    let byteUnit: String
    switch lang {
    case let l where l.hasPrefix("zh-Hans"): byteUnit = "字节"; units = ["KB", "MB", "GB", "TB"]
    case let l where l.hasPrefix("zh"):      byteUnit = "位元組"; units = ["KB", "MB", "GB", "TB"]
    case let l where l.hasPrefix("ja"):      byteUnit = "バイト"; units = ["KB", "MB", "GB", "TB"]
    case let l where l.hasPrefix("ko"):      byteUnit = "바이트"; units = ["KB", "MB", "GB", "TB"]
    case let l where l.hasPrefix("de"):      byteUnit = "Bytes"; units = ["KB", "MB", "GB", "TB"]
    case let l where l.hasPrefix("fr"):      byteUnit = "octets"; units = ["Ko", "Mo", "Go", "To"]
    case let l where l.hasPrefix("es"):      byteUnit = "bytes"; units = ["KB", "MB", "GB", "TB"]
    default:                                 byteUnit = "bytes"; units = ["KB", "MB", "GB", "TB"]
    }
    if bytes < 1000 {
        return "\(bytes) \(byteUnit)"
    }
    var value = Double(bytes)
    var idx = -1
    while value >= 1000 && idx < units.count - 1 {
        value /= 1000
        idx += 1
    }
    let nf = NumberFormatter()
    nf.locale = L.locale
    nf.numberStyle = .decimal
    nf.maximumFractionDigits = value < 10 ? 1 : 0
    nf.minimumFractionDigits = 0
    let num = nf.string(from: NSNumber(value: value)) ?? String(format: "%.1f", value)
    return "\(num) \(units[idx])"
}

/// Mac 主机概况：芯片 · 核心 · 内存 · GPU · 系统 · 架构 · 运行时长
/// （用于 Mac 栏底部设备信息行，尽量与 Android 栏字段数量对称）
struct MacDeviceInfo: Equatable {
    var chip: String?       // CPU 芯片名，如 "Apple M1" / "Intel Core i7"
    var cores: Int?         // 物理核心数
    var logicalCores: Int?  // 逻辑核心数（含超线程）
    var memoryBytes: Int64? // 物理内存字节数
    var gpu: String?        // GPU 芯片名，如 "Apple M1" / "Intel Iris Plus"
    var gpuCores: Int?      // GPU 核心数（Apple Silicon 有，Intel 可能无）
    var osVersion: String?  // macOS 版本，如 "14.5.0"
    var arch: String?       // 架构，如 "arm64" / "x86_64"
    var modelIdentifier: String? // 机器标识符，如 "Macmini9,1"
    var marketingModel: String?  // 营销型号名，如 "Mac mini"（取不到时回退标识符）
    var uptimeSeconds: TimeInterval? // 系统运行时长（秒）
    var loadAverage: Double? // 1 分钟 CPU 负载均值
    var processCount: Int?   // 当前进程数

    /// CPU 描述：芯片名，如 "Apple M1"
    var cpuText: String? {
        guard let c = chip, !c.isEmpty else { return nil }
        return c
    }

    /// 核心描述：物理(+逻辑)核心，如 "8 cores" / "8c / 16t"
    var coresText: String? {
        guard let physical = cores, physical > 0 else { return nil }
        if let logical = logicalCores, logical > physical {
            return "\(physical)c / \(logical)t"
        }
        return "\(physical) cores"
    }

    /// GPU 描述：芯片名 + 核心数，如 "Apple M1 (8c)" / "Intel Iris Plus"
    var gpuText: String? {
        guard let g = gpu, !g.isEmpty else { return nil }
        if let n = gpuCores { return "\(g) (\(n)c)" }
        return g
    }

    /// 系统版本描述，如 "macOS 14.5.0"
    var osText: String? {
        guard let v = osVersion, !v.isEmpty else { return nil }
        return "macOS \(v)"
    }

    /// 内存描述：如 "16 GB"
    var memoryText: String? {
        guard let b = memoryBytes, b > 0 else { return nil }
        let gb = Double(b) / 1_073_741_824.0
        return String(format: "%.0f GB", gb)
    }

    /// 运行时长描述：如 "1h 47m" / "3d 2h"
    var uptimeText: String? {
        guard let s = uptimeSeconds, s > 60 else { return nil }
        let total = Int(s)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    /// 负载描述：如 "load 2.33"
    var loadText: String? {
        guard let l = loadAverage else { return nil }
        return String(format: "load %.2f", l)
    }

    /// 进程数描述：如 "512 procs"
    var processText: String? {
        guard let n = processCount, n > 0 else { return nil }
        return "\(n) procs"
    }

    /// 是否有任何可显示字段
    var isEmpty: Bool {
        return marketingModel == nil && cpuText == nil && memoryText == nil &&
               gpuText == nil && osText == nil && arch == nil &&
               modelIdentifier == nil && uptimeText == nil && coresText == nil
    }
}

func entrySizeText(_ entry: FileEntry) -> String {
    if entry.isDirectory { return "—" }
    guard let size = entry.size else { return "—" }
    return storageSizeText(size)
}

func entryDateText(_ entry: FileEntry) -> String {
    guard let date = entry.modified else { return "—" }
    return entryDateFormatter.string(from: date)
}

/// Modified 列显示格式：固定 yyyy-MM-dd HH:mm:ss（补零），不受系统区域影响
private let entryDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f
}()

/// SF Symbol 可用性缓存：部分符号仅较新系统提供，缺失时回退，避免图标空白
private var symbolAvailability: [String: Bool] = [:]

private func availableSymbol(_ name: String, fallback: String) -> String {
    if let cached = symbolAvailability[name] {
        return cached ? name : fallback
    }
    let ok = NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    symbolAvailability[name] = ok
    return ok ? name : fallback
}

/// 按扩展名映射图标。只覆盖常见类型，冷门格式统一回退为通用文档图标。
func entrySymbol(_ entry: FileEntry) -> String {
    if entry.isSymlink { return "link" }
    if entry.isDirectory { return "folder.fill" }
    let ext = (entry.name as NSString).pathExtension.lowercased()
    switch ext {
    // 图片（含 RAW 与图标）
    case "jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "bmp", "tif", "tiff",
         "svg", "ico", "avif", "raw", "cr2", "nef", "arw", "dng":
        return "photo"
    // 设计源文件
    case "psd", "ai", "sketch", "fig", "xd", "afdesign":
        return availableSymbol("paintpalette", fallback: "photo")
    // 视频
    // 注：.ts 归入代码（TypeScript 更常见），MPEG-TS 用 .m2ts/.mts
    case "mp4", "mkv", "mov", "avi", "webm", "3gp", "m4v", "mpg", "mpeg",
         "wmv", "flv", "m2ts", "mts", "rmvb":
        return "film"
    // 音频
    case "mp3", "wav", "flac", "aac", "ogg", "m4a", "opus", "wma", "aiff",
         "ape", "alac", "amr", "mid", "midi":
        return "music.note"
    // 压缩包
    case "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "zst", "tgz", "tbz2", "lz4":
        return "doc.zipper"
    // 磁盘镜像 / 安装包
    case "iso", "img", "dmg", "vhd", "vmdk", "qcow2":
        return availableSymbol("opticaldisc", fallback: "externaldrive")
    case "apk", "aab", "xapk", "apks", "ipa":
        return "shippingbox"
    case "exe", "msi", "deb", "rpm", "appimage", "pkg":
        return availableSymbol("cube", fallback: "shippingbox")
    // 办公文档
    case "doc", "docx", "rtf", "odt", "pages":
        return availableSymbol("doc.richtext", fallback: "doc.text")
    case "xls", "xlsx", "ods", "numbers", "tsv":
        return availableSymbol("tablecells", fallback: "doc.text")
    case "ppt", "pptx", "odp", "key":
        return availableSymbol("chart.bar", fallback: "doc.richtext")
    case "pdf":
        return "doc.richtext"
    // 电子书
    case "epub", "mobi", "azw3", "djvu":
        return availableSymbol("book", fallback: "doc.text")
    // 代码 / 配置
    case "swift", "m", "mm", "h", "c", "cpp", "cc", "cs", "java", "kt", "kts",
         "js", "jsx", "ts", "tsx", "py", "rb", "go", "rs", "php", "dart", "lua",
         "scala", "sh", "bash", "zsh", "ps1", "bat", "sql", "r", "vue", "svelte",
         "ipynb", "proto", "graphql":
        return availableSymbol("curlybraces", fallback: "doc.text")
    case "html", "htm", "css", "scss", "sass", "less", "xml", "yaml", "yml",
         "toml", "ini", "conf", "cfg", "env", "plist", "gradle", "properties", "lock":
        return availableSymbol("chevron.left.forwardslash.chevron.right",
                               fallback: "doc.text")
    // 数据 / 文本
    case "json", "jsonl", "ndjson", "csv":
        return availableSymbol("tablecells", fallback: "doc.text")
    case "txt", "md", "markdown", "mdx", "log", "rst", "tex":
        return "doc.text"
    // 字体（用字符方框符号；textformat 会随界面语言渲染成「格式/書式」等文字且超宽）
    case "ttf", "otf", "woff", "woff2", "ttc", "eot":
        return availableSymbol("character.textbox",
                               fallback: availableSymbol("a.circle", fallback: "doc"))
    // 字幕
    case "srt", "ass", "ssa", "vtt", "sub", "idx", "lrc":
        return availableSymbol("captions.bubble", fallback: "doc.text")
    // 可执行 / 库 / 目标文件
    case "o", "a", "so", "dylib", "dll", "lib", "class", "jar", "war", "pyc", "wasm":
        return availableSymbol("cpu", fallback: "doc")
    // 数据库
    case "db", "sqlite", "sqlite3", "mdb", "realm":
        return availableSymbol("cylinder", fallback: "doc")
    // 证书 / 密钥（.key 归入 Keynote，此处不重复）
    case "pem", "crt", "cer", "keystore", "jks", "p12", "pfx", "pub", "asc", "gpg":
        return availableSymbol("key", fallback: "lock")
    // 种子 / 下载中转
    case "torrent":
        return availableSymbol("arrow.down.circle", fallback: "doc")
    case "crdownload", "part", "download", "tmp", "temp", "bak", "swp":
        return availableSymbol("doc.badge.gearshape", fallback: "doc")
    // 邮件
    case "eml", "msg", "mbox":
        return availableSymbol("envelope", fallback: "doc.text")
    // 网页快捷方式 / 联系人 / 日历
    case "webloc", "url", "website":
        return "globe"
    case "vcf", "ics":
        return availableSymbol("calendar", fallback: "doc.text")
    default:
        return "doc"
    }
}

/// 目录在前、同类按名称排序
func sortedEntries(_ entries: [FileEntry]) -> [FileEntry] {
    entries.sorted {
        if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
        return $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
}

func joinPath(_ base: String, _ name: String) -> String {
    base.hasSuffix("/") ? base + name : base + "/" + name
}

func parentPath(_ path: String) -> String? {
    let trimmed = path.hasSuffix("/") && path.count > 1
        ? String(path.dropLast())
        : path
    guard trimmed != "/" else { return nil }
    let parent = (trimmed as NSString).deletingLastPathComponent
    return parent.isEmpty ? "/" : parent
}

// MARK: - 进程执行

struct ProcessResult {
    let exitCode: Int32
    let stdout: String
    let stderr: String
}

/// 在后台线程执行外部命令（调用方负责不在主线程调用）
func runProcess(_ launchPath: String, _ arguments: [String]) throws -> ProcessResult {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: launchPath)
    process.arguments = arguments

    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe

    try process.run()
    // 先读后等，避免输出超过管道缓冲区导致死锁
    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    return ProcessResult(
        exitCode: process.terminationStatus,
        stdout: String(data: outData, encoding: .utf8) ?? "",
        stderr: String(data: errData, encoding: .utf8) ?? ""
    )
}

/// 二进制安全版 runProcess：stdout 返回原始 Data，不做 UTF-8 解码。
/// 用于 `adb exec-out screencap -p` 等输出 PNG 二进制的命令
/// （runProcess 的 String 解码会破坏二进制数据）。
func runProcessData(_ launchPath: String, _ arguments: [String]) throws -> (exitCode: Int32, stdout: Data, stderr: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: launchPath)
    process.arguments = arguments

    let outPipe = Pipe()
    let errPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = errPipe

    try process.run()
    // 先读后等，避免输出超过管道缓冲区导致死锁
    let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
    let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    return (process.terminationStatus, outData,
            String(data: errData, encoding: .utf8) ?? "")
}

/// 从可能混入调试文本的 screencap 输出中提取完整 PNG。
/// 部分旧 ROM（如 Android 7.x）会在 exec-out 的 stdout 前面混入
/// "minLayer = …capture ok…" 调试行；按 PNG 魔数定位起点、IEND 块校验结尾，
/// 提取失败返回 nil，调用方回退「设备临时文件 + pull」路径。
func extractPNG(from data: Data) -> Data? {
    let magic = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    let iend = Data([0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])
    guard let start = data.range(of: magic),
          let end = data.range(of: iend, options: .backwards),
          end.upperBound > start.lowerBound else { return nil }
    let png = data.subdata(in: start.lowerBound..<end.upperBound)
    // PNG 最小合法体积远大于 100 字节，过滤碎片误匹配
    return png.count > 100 ? png : nil
}

// MARK: - Shell 路径处理

/// 把设备端路径包成 shell 单引号安全字符串，用于 `adb shell stat/find` 等命令。
/// `adb shell` 会把后续参数拼成一条命令字符串在设备端执行，含空格或非 ASCII 字符的
/// 文件名若不加引号会被拆断，导致 stat 查不到文件、传输进度拿不到已写入大小。
/// 单引号内部无法直接表示单引号，按 `'\''` 转义。
func quotedShellPath(_ path: String) -> String {
    "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

/// 查询设备端单个文件的已写入大小（shell 转义后的 stat）。
/// 返回 nil 表示查询失败（文件尚未创建等），调用方据此保持进度不变。
func remoteFileWrittenBytes(_ adb: String, serial: String, path: String) -> Int64? {
    guard let r = try? runProcess(
            adb, ["-s", serial, "shell", "stat", "-c", "%s", quotedShellPath(path)]),
          r.exitCode == 0 else { return nil }
    return Int64(r.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
}

// MARK: - ADB 桥接

enum ADBError: LocalizedError {
    case notInstalled
    /// 关联本地化 key 与路径参数（渲染时再取值，切换语言后不残留旧文案）
    case manualPathInvalid(String, String)
    case noDevice
    case multipleDevices
    case deviceNotReady(String, String)
    case commandFailed(String)
    /// 目标不是目录（关联路径，渲染时取当前语言）
    case notDirectory(String)
    /// 非 ADB 错误（如 FileManager）：保留原始描述，渲染时原样显示
    case underlying(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled:
            return L.s("error.adbMissing")
        case .manualPathInvalid(let key, let path):
            return L.f(key, path)
        case .noDevice:
            return L.s("error.noDevice")
        case .multipleDevices:
            return L.s("error.multipleDevices")
        case .deviceNotReady(let serial, let state):
            return L.f("error.deviceNotReadyFormat", serial, state)
        case .commandFailed(let message):
            return message
        case .notDirectory(let path):
            return L.f("error.notDirectoryFormat", path)
        case .underlying(let message):
            return message
        }
    }
}

struct ADBDevice {
    let serial: String
    let state: String
    let model: String?
}

/// 导航用的设备解析缓存（5s TTL）：避免每次进目录都串行跑 adb devices。
/// 线程安全，供后台加载闭包使用。
final class DeviceCache: @unchecked Sendable {
    static let shared = DeviceCache()
    private let lock = NSLock()
    private var entry: (serial: String, model: String?, at: CFAbsoluteTime)?

    func resolve(_ adb: String) throws -> ADBDevice {
        lock.lock()
        let cached = entry
        lock.unlock()
        // 指定了无线设备时，缓存必须是它才可复用（否则切换瞬间会拿到旧 USB 设备）
        let preferred = ADB.preferredSerial
        if let c = cached, CFAbsoluteTimeGetCurrent() - c.at < 5,
           preferred == nil || c.serial == preferred {
            return ADBDevice(serial: c.serial, state: "device", model: c.model)
        }
        let device = try ADB.resolveDevice(adb)
        lock.lock()
        entry = (device.serial, device.model, CFAbsoluteTimeGetCurrent())
        lock.unlock()
        return device
    }

    /// 无线切换 / 断开后立即失效缓存
    func invalidate() {
        lock.lock()
        entry = nil
        lock.unlock()
    }
}

/// adb 可执行文件的解析结果
struct ADBResolution {
    let path: String?
    /// true = 用户在设置里手动指定；false = 自动探测命中
    let isManual: Bool
    /// 手动指定但不可用时，给出具体原因
    /// 手动路径失效原因：存 (key, 路径参数)，渲染时取当前语言
    let manualProblem: (key: String, path: String)?

    var isAvailable: Bool { path != nil }
}

enum ADB {
    /// 官方引导链接（均为稳定地址）
    static let downloadURL = URL(string: "https://developer.android.com/tools/releases/platform-tools")!
    static let macZipURL = URL(
        string: "https://dl.google.com/android/repository/platform-tools-latest-darwin.zip")!
    static let brewCommand = "brew install --cask android-platform-tools"
    static let pathExportCommand = "export PATH=\"$PATH:$HOME/platform-tools\""

    /// 无线连接后优先使用的设备 serial（ip:port）；nil = 自动取唯一设备。
    /// 无线与 USB 同时在列时用它消歧，避免 multipleDevices 报错。
    private static let preferredLock = NSLock()
    private static var _preferredSerial: String?
    static var preferredSerial: String? {
        get {
            preferredLock.lock()
            defer { preferredLock.unlock() }
            return _preferredSerial
        }
        set {
            preferredLock.lock()
            _preferredSerial = newValue
            preferredLock.unlock()
        }
    }

    static var manualPath: String? {
        guard let raw = UserDefaults.standard.string(forKey: "ADBPathOverride") else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// GUI 应用的 PATH 很精简，按常见安装位置逐一探测
    static func candidatePaths() -> [String] {
        let fm = FileManager.default
        var candidates: [String] = [
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            "/usr/bin/adb",
            fm.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Android/sdk/platform-tools/adb").path,
            "/opt/android-sdk/platform-tools/adb",
            "/usr/local/share/android-sdk/platform-tools/adb",
            fm.homeDirectoryForCurrentUser
                .appendingPathComponent("platform-tools/adb").path
        ]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            candidates += path.split(separator: ":").map { String($0) + "/adb" }
        }
        return candidates
    }

    /// 解析当前生效的 adb：手动优先，其次自动探测
    static func resolve() -> ADBResolution {
        let fm = FileManager.default
        if let manual = manualPath {
            let expanded = (manual as NSString).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) {
                return ADBResolution(path: expanded, isManual: true, manualProblem: nil)
            }
            // 手动路径失效时不静默回退，明确告知原因（避免“设置了却没生效”的困惑）。
            // 只存 key+参数，渲染时再取当前语言文案。
            let key = fm.fileExists(atPath: expanded)
                ? "settings.errNotExecutableFormat" : "settings.errNotExistFormat"
            return ADBResolution(path: nil, isManual: true, manualProblem: (key, expanded))
        }
        let hit = candidatePaths().first { fm.isExecutableFile(atPath: $0) }
        return ADBResolution(path: hit, isManual: false, manualProblem: nil)
    }

    static func findExecutable() -> String? { resolve().path }

    /// 读取 adb 版本；同时用于校验手动指定的文件是否真的是 adb
    static func version(_ path: String) -> String? {
        guard let result = try? runProcess(path, ["version"]), result.exitCode == 0 else {
            return nil
        }
        let text = result.stdout.isEmpty ? result.stderr : result.stdout
        guard text.contains("Android Debug Bridge") else { return nil }
        return text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("Version") } ?? text.split(separator: "\n").first.map(String.init)
    }

    /// 校验候选路径：返回 (可用路径, 版本) 或失败原因
    static func validate(path raw: String) -> (path: String, version: String)? {
        let expanded = (raw as NSString).expandingTildeInPath
        guard FileManager.default.isExecutableFile(atPath: expanded) else { return nil }
        guard let v = version(expanded) else { return nil }
        return (expanded, v)
    }

    static func listDevices(_ adb: String) throws -> [ADBDevice] {
        let result = try runProcess(adb, ["devices", "-l"])
        guard result.exitCode == 0 else {
            throw ADBError.commandFailed(
                result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var devices: [ADBDevice] = []
        for line in result.stdout.split(separator: "\n").dropFirst() {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
                .map(String.init)
            guard fields.count >= 2 else { continue }
            let state = fields[1]
            guard state == "device" || state == "unauthorized" || state == "offline" else {
                continue
            }
            let model = fields.first { $0.hasPrefix("model:") }?
                .replacingOccurrences(of: "model:", with: "")
            devices.append(ADBDevice(serial: fields[0], state: state, model: model))
        }
        return devices
    }

    /// 选定唯一在线设备（无线连接启用时优先选 preferredSerial）
    static func resolveDevice(_ adb: String) throws -> ADBDevice {
        let devices = try listDevices(adb)
        guard !devices.isEmpty else { throw ADBError.noDevice }
        // 无线设备优先：USB 同时在列也能确定选无线；
        // 不在列则回退常规路径（无线掉线、USB 还在时自动回退 USB）
        if let preferred = preferredSerial,
           let match = devices.first(where: { $0.serial == preferred }) {
            guard match.state == "device" else {
                throw ADBError.deviceNotReady(match.serial, match.state)
            }
            return match
        }
        guard devices.count == 1 else { throw ADBError.multipleDevices }
        let device = devices[0]
        guard device.state == "device" else {
            throw ADBError.deviceNotReady(device.serial, device.state)
        }
        return device
    }

    /// shell 单引号包裹，防注入/分词
    static func shellQuote(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func firstLine(_ text: String) -> String? {
        text.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }

    /// 设备端新建文件夹（不带 -p：同名已存在时报错而非静默成功）
    static func makeDirectory(_ adb: String, serial: String, path: String) throws {
        let result = try runProcess(adb, ["-s", serial, "shell", "mkdir", shellQuote(path)])
        guard result.exitCode == 0 else {
            throw ADBError.commandFailed(
                firstLine(result.stderr + "\n" + result.stdout) ?? L.f("error.createFolderPathFormat", path))
        }
    }

    /// 设备端删除（rm -rf：目录连同内容删除；符号链接只删链接本身，不跟随）
    static func remove(_ adb: String, serial: String, paths: [String]) throws {
        guard !paths.isEmpty else { return }
        let args = ["-s", serial, "shell", "rm", "-rf"] + paths.map(shellQuote)
        let result = try runProcess(adb, args)
        guard result.exitCode == 0 else {
            throw ADBError.commandFailed(
                firstLine(result.stderr + "\n" + result.stdout) ?? L.s("error.delete"))
        }
    }

    /// 设备端重命名（同目录 mv）。先显式检查目标不存在再移动：
    /// mv 的目标若是已存在目录会把源移动进去而非报错，必须先拦截。
    /// Android 7.x 的 toybox mv 无 -n 选项，用 [ -e ] 判断（真机验证过）。
    static func rename(_ adb: String, serial: String, from: String, to: String) throws {
        let src = shellQuote(from)
        let dst = shellQuote(to)
        // 一条 shell 完成「目标存在检查 + mv」，避免两次 adb 往返的竞态窗口
        let script = "if [ -e \(dst) ]; then echo MACDROID_EXISTS; exit 3; fi; mv \(src) \(dst)"
        let result = try runProcess(adb, ["-s", serial, "shell", script])
        if result.stdout.contains("MACDROID_EXISTS") {
            throw ADBError.commandFailed(L.f("newFolder.errExistsFormat",
                                             (to as NSString).lastPathComponent))
        }
        guard result.exitCode == 0 else {
            throw ADBError.commandFailed(
                firstLine(result.stderr + "\n" + result.stdout) ?? L.s("rename.failed"))
        }
    }

    /// 通过 adb shell 列出目录；路径用单引号包裹防止 shell 注入/分词
    static func listDirectory(_ adb: String, serial: String, path: String) throws -> [FileEntry] {
        // 补尾斜杠：/sdcard 这类符号链接不带斜杠时 ls 只列链接本身而非目录内容
        let dirPath = path.hasSuffix("/") ? path : path + "/"
        let quoted = "'" + dirPath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let result = try runProcess(adb, ["-s", serial, "shell", "ls", "-la", quoted])
        // 先解析再判错：ls 对个别无权 stat 的条目会报 Permission denied 并返回非零退出码，
        // 但 stdout 仍是完整可用的目录列表（如根目录 /）；只有解析不出条目才算失败
        var entries = parseLS(result.stdout)
        if !entries.isEmpty {
            // ls 的修改时间只到分钟（秒恒为 00）。补一次批量 stat 取 epoch 秒，
            // 按名回填精确 mtime；stat 不可用的 ROM 静默保留分钟精度。
            entries = fillPreciseMtimes(entries, adb: adb, serial: serial, dirPath: dirPath)
            return entries
        }
        if result.exitCode == 0 { return [] }
        let message = (result.stderr + "\n" + result.stdout)
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? L.f("error.readDirFormat", dirPath)
        throw ADBError.commandFailed(message)
    }

    /// 批量 stat 取秒级 mtime 并按文件名回填。
    /// 一条 shell 内 cd + 三个 glob（* / .[!.]* / ..?*）覆盖普通与点文件、排除 . 和 ..，
    /// 单次 adb 往返（真机实测 ~40ms）。输出行格式 "%Y %n"（epoch 秒 + 名字），
    /// 名字可含空格——按首个空格分割；含换行的极端文件名匹配不上则保留 ls 分钟值。
    /// 用 %Y（mtime epoch）不受设备时区影响；符号链接跟随目标（与 ls -la 行为一致性
    /// 由 UI 的链接标识兜底，时间显示目标 mtime 更有用）。
    private static func fillPreciseMtimes(_ entries: [FileEntry], adb: String,
                                          serial: String, dirPath: String) -> [FileEntry] {
        let quoted = "'" + dirPath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let script = "cd \(quoted) && stat -c '%Y %n' -- * .[!.]* ..?* 2>/dev/null"
        guard let r = try? runProcess(adb, ["-s", serial, "shell", script]),
              !r.stdout.isEmpty else { return entries }
        var mtimes: [String: Date] = [:]
        for line in r.stdout.split(separator: "\n") {
            guard let sp = line.firstIndex(of: " "),
                  let epoch = TimeInterval(line[line.startIndex..<sp]) else { continue }
            let name = String(line[line.index(after: sp)...])
            mtimes[name] = Date(timeIntervalSince1970: epoch)
        }
        guard !mtimes.isEmpty else { return entries }
        return entries.map { e in
            guard let precise = mtimes[e.name] else { return e }
            var copy = e
            copy.modified = precise
            return copy
        }
    }

    /// 探测 Android 常用目录哪些真实存在（一条 shell 批量 [ -d ]，单次 adb 往返）。
    /// 不存在的目录不进快捷菜单——不同厂商/用户目录差异大（如无 Screenshots）。
    static func existingQuickDirs(_ adb: String, serial: String) -> [QuickDir] {
        let candidates: [(sub: String, symbol: String, key: String)] = [
            ("Download", "arrow.down.circle", "quick.downloads"),
            ("DCIM/Camera", "camera", "quick.camera"),
            ("DCIM", "photo.on.rectangle", "quick.dcim"),
            ("Pictures/Screenshots", "rectangle.on.rectangle", "quick.screenshots"),
            ("Pictures", "photo", "quick.pictures"),
            ("Movies", "video", "quick.movies"),
            ("Music", "music.note", "quick.music"),
            ("Documents", "doc", "quick.documents"),
        ]
        // 输出 "1 <sub>" / "0 <sub>"，按行解析；路径全为固定常量无注入风险
        let script = candidates.map { c in
            "[ -d '/sdcard/\(c.sub)' ] && echo '1 \(c.sub)' || echo '0 \(c.sub)'"
        }.joined(separator: "; ")
        guard let r = try? runProcess(adb, ["-s", serial, "shell", script]),
              !r.stdout.isEmpty else { return [] }
        var exists = Set<String>()
        for line in r.stdout.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1)
            if parts.count == 2, parts[0] == "1" {
                exists.insert(String(parts[1]))
            }
        }
        return candidates.compactMap { c in
            exists.contains(c.sub)
                ? QuickDir(symbol: c.symbol, nameKey: c.key, path: "/sdcard/" + c.sub)
                : nil
        }
    }

    /// 设备端文件/目录总字节数（目录递归求和），用作下载进度分母
    // MARK: - 无线连接（adb tcpip 5555）

    /// 读取设备当前 Wi‑Fi IPv4。优先 wlan0，回退任意非回环接口（以太网设备等）。
    /// 设备未连 Wi‑Fi / 无 IP 时返回 nil。
    static func wirelessIPv4(_ adb: String, serial: String) -> String? {
        for extra in [["-f", "inet", "addr", "show", "wlan0"], ["-f", "inet", "addr"]] {
            guard let r = try? runProcess(adb, ["-s", serial, "shell", "ip"] + extra),
                  r.exitCode == 0 else { continue }
            for line in r.stdout.split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                guard t.hasPrefix("inet ") else { continue }
                let ip = t.dropFirst(5).split(separator: "/").first.map(String.init) ?? ""
                if ip.isEmpty || ip.hasPrefix("127.") { continue }
                return ip
            }
        }
        return nil
    }

    /// 在已连接的（USB）设备上开启 TCP 调试：adbd 重启并监听 port。
    static func enableTcpip(_ adb: String, serial: String, port: Int = 5555) throws {
        let r = try runProcess(adb, ["-s", serial, "tcpip", String(port)])
        guard r.exitCode == 0 else {
            throw ADBError.commandFailed(
                firstLine(r.stderr + "\n" + r.stdout) ?? L.s("wireless.errorTcpip"))
        }
    }

    /// 连接网络设备（adb connect）。成功输出形如 "connected to ip:5555"
    /// 或 "already connected to ip:5555"。
    /// 若首次失败且是 "No route to host"（macOS 本地网络权限导致的旧 adb server
    /// 状态等），重启 adb server 后重试一次。
    static func connectTCP(_ adb: String, address: String) throws {
        var lastOut = ""
        for attempt in 0..<2 {
            let r = try? runProcess(adb, ["connect", address])
            let out = (r?.stdout ?? "") + "\n" + (r?.stderr ?? "")
            lastOut = out
            if let r, r.exitCode == 0, out.lowercased().contains("connected to") { return }
            let lower = out.lowercased()
            if attempt == 0 && (lower.contains("no route to host") || lower.contains("connection refused")) {
                _ = try? runProcess(adb, ["kill-server"])
                Thread.sleep(forTimeInterval: 0.5)
                continue
            }
            break
        }
        throw ADBError.commandFailed(firstLine(lastOut) ?? L.s("wireless.errorConnect"))
    }

    /// 单次 adb connect，不做 server 重启重试（扫描/自动重连探测用，快速失败）
    static func connectTCPOnce(_ adb: String, address: String) -> Bool {
        guard let r = try? runProcess(adb, ["connect", address]) else { return false }
        let out = r.stdout + "\n" + r.stderr
        return r.exitCode == 0 && out.lowercased().contains("connected to")
    }

    /// 断开网络设备（adb disconnect；失败静默）
    static func disconnectTCP(_ adb: String, address: String) {
        _ = try? runProcess(adb, ["disconnect", address])
    }

    /// 轮询等待指定 serial 以 device 状态出现在 adb devices 中
    static func waitDeviceOnline(_ adb: String, serial: String, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let devices = try? listDevices(adb),
               devices.contains(where: { $0.serial == serial && $0.state == "device" }) {
                return true
            }
            Thread.sleep(forTimeInterval: 0.35)
        } while Date() < deadline
        return false
    }

    /// 读取设备的硬件身份（ro.serialno + 型号）。IP 变化后扫描网段找到候选主机时，
    /// 用它确认「还是同一台设备」。USB 与无线连接读到的 serial 一致（真机验证过）。
    static func deviceIdentity(_ adb: String, address: String)
        -> (serial: String?, model: String?)? {
        guard let r = try? runProcess(adb, ["-s", address, "shell",
                                             "getprop ro.serialno; getprop ro.product.model"]),
              r.exitCode == 0 else { return nil }
        let lines = r.stdout.split(separator: "\n").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let serial = lines.first.flatMap { $0.isEmpty ? nil : $0 }
        let model = lines.dropFirst().first.flatMap { $0.isEmpty ? nil : $0 }
        guard serial != nil || model != nil else { return nil }
        return (serial, model)
    }

    // MARK: 本地网段扫描（IP 变化后的无线重连）

    /// 本地活跃 IPv4 接口所在 /24 网段的候选主机地址（排除自身）。
    static func localSubnetHosts() -> [String] {
        var hosts = Set<String>()
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            defer { ptr = p.pointee.ifa_next }
            let flags = Int32(p.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0,
                  (flags & IFF_POINTOPOINT) == 0 else { continue }
            let name = String(cString: p.pointee.ifa_name)
            // 跳过代理 TUN / AirDrop / 低延迟接口：TUN 会「假装」所有端口都开着
            guard !name.hasPrefix("utun"), !name.hasPrefix("awdl"),
                  !name.hasPrefix("llw") else { continue }
            guard let addr = p.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                              &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            guard let ip = ipv4Value(String(cString: buf)) else { continue }
            // 统一按 /24 粒度扫描（/16 之类大网段不整段扫）
            let base = ip & 0xFFFFFF00
            for last in 1...254 {
                let host = base | UInt32(last)
                if host == ip { continue }
                hosts.insert(ipv4String(host))
            }
        }
        return hosts.sorted()
    }

    /// 非阻塞 TCP 连接探测 host:port 是否开放
    static func tcpPortOpen(host: String, port: Int, timeout: TimeInterval) -> Bool {
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = UInt16(port).bigEndian
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return false }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL, 0) | O_NONBLOCK)
        let rc = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if rc == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        guard poll(&pfd, 1, Int32(timeout * 1000)) > 0 else { return false }
        var soErr: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &soErr, &len) == 0 else { return false }
        return soErr == 0
    }

    /// 扫描本地网段中开放指定端口的主机（并发探测，单主机超时 0.35s）
    static func scanSubnetForOpenPort(port: Int = 5555, timeout: TimeInterval = 0.35) -> [String] {
        let hosts = localSubnetHosts()
        guard !hosts.isEmpty else { return [] }
        let lock = NSLock()
        var found: [String] = []
        let group = DispatchGroup()
        let sem = DispatchSemaphore(value: 48)
        for host in hosts {
            group.enter()
            sem.wait()
            DispatchQueue.global(qos: .utility).async {
                if tcpPortOpen(host: host, port: port, timeout: timeout) {
                    lock.lock()
                    found.append(host)
                    lock.unlock()
                }
                sem.signal()
                group.leave()
            }
        }
        group.wait()
        return found.sorted()
    }

    private static func ipv4Value(_ s: String) -> UInt32? {
        var a = in_addr()
        guard inet_pton(AF_INET, s, &a) == 1 else { return nil }
        return UInt32(bigEndian: a.s_addr)
    }

    private static func ipv4String(_ v: UInt32) -> String {
        "\((v >> 24) & 0xFF).\((v >> 16) & 0xFF).\((v >> 8) & 0xFF).\(v & 0xFF)"
    }

    /// 设备端文件/目录总字节数（目录递归求和），用作下载进度分母
    /// 读取设备存储容量。用 `df -k`（1K 块）避免 -h 的舍入；
    /// 输出列：Filesystem 1K-blocks Used Available Use% Mounted-on
    static func storage(_ adb: String, serial: String, path: String = "/sdcard") -> StorageInfo? {
        guard let r = try? runProcess(adb, ["-s", serial, "shell", "df", "-k", shellQuote(path)]),
              r.exitCode == 0 else { return nil }
        for line in r.stdout.split(separator: "\n").dropFirst() {
            let f = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            // 有些 ROM 的 Filesystem 名含空格导致列偏移，故从尾部取 Use%/挂载点前的三列
            guard f.count >= 6 else { continue }
            // 定位形如 "42%" 的列，其前三列即 total/used/available
            guard let pctIdx = f.firstIndex(where: { $0.hasSuffix("%") }), pctIdx >= 3 else { continue }
            guard let total = Int64(f[pctIdx - 3]),
                  let used = Int64(f[pctIdx - 2]),
                  let avail = Int64(f[pctIdx - 1]) else { continue }
            let mount = f.count > pctIdx + 1 ? f[(pctIdx + 1)...].joined(separator: " ") : path
            return StorageInfo(total: total * 1024, used: used * 1024,
                               available: avail * 1024, label: mount)
        }
        return nil
    }

    /// 批量读取设备属性 + 电量（单次 adb 往返，约 90ms）。
    /// 用分隔标记切分，缺失字段留空，兼容不同 ROM。
    static func deviceInfo(_ adb: String, serial: String) -> AndroidDeviceInfo? {
        let script = """
        getprop ro.product.brand; echo ---;
        getprop ro.product.model; echo ---;
        getprop ro.build.version.release; echo ---;
        getprop ro.build.version.sdk; echo ---;
        getprop ro.product.cpu.abi; echo ---;
        dumpsys battery | grep -E 'level:|status:'
        """
        guard let r = try? runProcess(adb, ["-s", serial, "shell", script]),
              r.exitCode == 0 else { return nil }
        let parts = r.stdout.components(separatedBy: "---")
        func field(_ i: Int) -> String? {
            guard i < parts.count else { return nil }
            let s = parts[i].trimmingCharacters(in: .whitespacesAndNewlines)
            return s.isEmpty ? nil : s
        }
        var info = AndroidDeviceInfo(
            brand: field(0), model: field(1),
            androidVersion: field(2), sdkLevel: field(3), abi: field(4))
        // 电量段：level: 100 / status: 2(充电) 5(满)
        if parts.count > 5 {
            for line in parts[5].split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("level:") {
                    info.batteryLevel = Int(t.dropFirst(6).trimmingCharacters(in: .whitespaces))
                } else if t.hasPrefix("status:") {
                    let code = Int(t.dropFirst(7).trimmingCharacters(in: .whitespaces)) ?? 0
                    info.batteryCharging = (code == 2 || code == 5)
                }
            }
        }
        // 全空视为不可用
        if info.nameText == nil && info.systemText == nil && info.batteryLevel == nil { return nil }
        // 内核版本 / 内存 / 运行时长：单独一次调用，失败仅影响这些附加字段，不波及主信息
        collectAndroidExtraInfo(adb, serial: serial, into: &info)
        return info
    }

    /// 补充读取处理器型号 / 内核版本 / 内存总量 / 运行时长（Android 7 的 toybox 可能缺 awk/grep，
    /// 故不依赖 exit code，逐条解析输出，取不到即留空）。
    private static func collectAndroidExtraInfo(_ adb: String, serial: String,
                                                 into info: inout AndroidDeviceInfo) {
        // 处理器/SoC 型号：逐个属性键回退（各厂商实现不一）
        // 优先 ro.board.platform，其次 ro.hardware，再次 ro.product.board
        for key in ["ro.board.platform", "ro.hardware", "ro.product.board"] {
            if let r = try? runProcess(adb, ["-s", serial, "shell", "getprop", key]),
               r.exitCode == 0 {
                let s = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                // 过滤空值和明显无效值
                if !s.isEmpty && s != "unknown" {
                    info.processor = s
                    break
                }
            }
        }
        // 优先组合 ro.soc.manufacturer + ro.soc.model（Android 12+）
        if let rMfr = try? runProcess(adb, ["-s", serial, "shell", "getprop", "ro.soc.manufacturer"]),
           let rModel = try? runProcess(adb, ["-s", serial, "shell", "getprop", "ro.soc.model"]),
           rMfr.exitCode == 0, rModel.exitCode == 0 {
            let mfr = rMfr.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let model = rModel.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !mfr.isEmpty && !model.isEmpty && mfr != "unknown" {
                info.processor = "\(mfr) \(model)"
            }
        }
        guard let r = try? runProcess(adb, ["-s", serial, "shell", "uname -r"]) else { return }
        if r.exitCode == 0 {
            let s = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { info.kernelVersion = s }
        }
        // /proc/meminfo 首行 "MemTotal:  3912344 kB"
        if let r = try? runProcess(adb, ["-s", serial, "shell", "cat /proc/meminfo"]),
           r.exitCode == 0 {
            for line in r.stdout.split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("MemTotal:") {
                    // 去掉 "MemTotal:" 后取数字（kB）
                    let kb = t.dropFirst("MemTotal:".count)
                        .trimmingCharacters(in: CharacterSet(charactersIn: " kB"))
                    info.memoryTotalMB = Int64(kb).map { $0 / 1024 }
                    break
                }
            }
        }
        // /proc/uptime 首个数字为运行秒数（用 cut 避免 awk）
        if let r = try? runProcess(adb, ["-s", serial, "shell",
                                         "cat /proc/uptime"]),
           r.exitCode == 0 {
            let first = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                .split(separator: " ").first.map(String.init) ?? ""
            info.uptimeSeconds = Int64(first.split(separator: ".").first.map(String.init) ?? "")
        }
    }

    /// 采集本机 Mac 概况：CPU、核心、内存、GPU、macOS 版本、架构、机器标识符、运行时长。
    /// sysctl 取硬件参数；ProcessInfo 取系统版本/架构；system_profiler 取 GPU；
    /// uptime 命令取运行时长；mach host_statistics 取 1 分钟负载；ps 取进程数。
    static func collectMacDeviceInfo() -> MacDeviceInfo {
        var info = MacDeviceInfo()

        // 1) CPU 芯片名：Apple Silicon 用 hw.brand，Intel 用 machdep.cpu.brand_string
        info.chip = runSysctl("hw.brand")
            ?? runSysctl("machdep.cpu.brand_string")?
                .replacingOccurrences(of: "(R)", with: "")
                .replacingOccurrences(of: "(TM)", with: "")
            ?? runSysctl("hw.model")   // 兜底
        info.chip = info.chip?.trimmingCharacters(in: .whitespacesAndNewlines)

        // 2) 物理核心 / 逻辑核心
        if let s = runSysctl("hw.physicalcpu") {
            info.cores = Int(s.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let s = runSysctl("hw.logicalcpu") {
            info.logicalCores = Int(s.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // 3) 物理内存字节数
        if let s = runSysctl("hw.memsize") {
            info.memoryBytes = Int64(s.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // 4) 架构 + 机器标识符 + 营销型号名
        info.arch = runSysctl("hw.machine")?.trimmingCharacters(in: .whitespacesAndNewlines)
        info.modelIdentifier = runSysctl("hw.model")?.trimmingCharacters(in: .whitespacesAndNewlines)
        // 营销型号名（如 "Mac mini"）从 system_profiler SPHardwareDataType 的 "Model Name" 取；
        // 取不到时回退到机器标识符
        info.marketingModel = collectMacModelName() ?? info.modelIdentifier

        // 5) macOS 版本：用结构化数字，不受系统语言影响；patch=0 时省略
        let ver = ProcessInfo.processInfo.operatingSystemVersion
        if ver.patchVersion > 0 {
            info.osVersion = "\(ver.majorVersion).\(ver.minorVersion).\(ver.patchVersion)"
        } else {
            info.osVersion = "\(ver.majorVersion).\(ver.minorVersion)"
        }

        // 6) GPU：system_profiler SPDisplaysDataType — 芯片名 + 核心数
        collectGPUInfo(into: &info)

        // 7) 系统运行时长（ProcessInfo.systemUptime，秒）
        info.uptimeSeconds = ProcessInfo.processInfo.systemUptime

        // 8) 1 分钟负载均值（getloadavg C 函数）
        var loads: [Double] = [0, 0, 0]
        if getloadavg(&loads, 3) == 3 {
            info.loadAverage = loads[0]
        }

        // 9) 进程数（sysctl kern.proc.all 的长度）
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size: Int = 0
        sysctl(&mib, 4, nil, &size, nil, 0)
        info.processCount = size / MemoryLayout<kinfo_proc>.stride

        // 全空视为不可用
        if info.isEmpty { return info }
        return info
    }

    /// 从 system_profiler SPHardwareDataType 解析 "Model Name"（营销型号名，如 "Mac mini"）。
    private static func collectMacModelName() -> String? {
        guard let r = try? runProcess("/usr/sbin/system_profiler",
                                       ["SPHardwareDataType"]),
              r.exitCode == 0 else { return nil }
        for line in r.stdout.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("Model Name:") {
                let s = t.dropFirst("Model Name:".count)
                           .trimmingCharacters(in: .whitespacesAndNewlines)
                return s.isEmpty ? nil : s
            }
        }
        return nil
    }

    /// 从 system_profiler SPDisplaysDataType 解析 GPU 芯片名和核心数。
    /// Apple Silicon: "Chipset Model: Apple M1" / "Total Number of Cores: 8"
    /// Intel Mac:     "Chipset Model: Intel Iris Plus Graphics 640"
    private static func collectGPUInfo(into info: inout MacDeviceInfo) {
        guard let r = try? runProcess("/usr/sbin/system_profiler",
                                       ["SPDisplaysDataType"]),
              r.exitCode == 0 else { return }
        for line in r.stdout.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("Chipset Model:") {
                if info.gpu == nil {
                    info.gpu = t.dropFirst("Chipset Model:".count)
                                  .trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } else if t.hasPrefix("Total Number of Cores:") {
                if info.gpuCores == nil {
                    info.gpuCores = Int(t.dropFirst("Total Number of Cores:".count)
                                          .trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
        }
    }

    /// 执行 sysctl -n <name>，返回 stdout（失败返回 nil）
    private static func runSysctl(_ name: String) -> String? {
        guard let r = try? runProcess("/usr/sbin/sysctl", ["-n", name]),
              r.exitCode == 0 else { return nil }
        let s = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    static func remoteTotalBytes(_ adb: String, serial: String, path: String, isDirectory: Bool) -> Int64 {
        if !isDirectory {
            return remoteFileWrittenBytes(adb, serial: serial, path: path) ?? 0
        }
        let quoted = quotedShellPath(path)
        // toybox find 的 -exec 经 adb 二次解析易丢 \;；用 find -print0 | xargs -0 stat 更稳
        let cmd = "find \(quoted) -type f -print0 | xargs -0 stat -c %s"
        guard let r = try? runProcess(adb, ["-s", serial, "shell", cmd]) else { return 0 }
        return r.stdout.split(separator: "\n").reduce(Int64(0)) {
            $0 + (Int64($1.trimmingCharacters(in: .whitespaces)) ?? 0)
        }
    }

    /// 列出设备已安装应用。用 `pm list packages -f` 一次取回全部包名，
    /// `package:<apk路径>=<包名>` 行解析；系统应用靠 apk 路径前缀（/system、/product 等）判定。
    /// 体积用一条 `stat -c '%s %n'` 批量取所有 apk 字节数（并按需回退到 `du -k`），
    /// 避免逐包 spawn adb 拖慢加载。
    static func listApps(_ adb: String, serial: String) throws -> [AndroidApp] {
        let result = try runProcess(adb, ["-s", serial, "shell", "pm", "list", "packages", "-f"])
        let systemPrefixes = ["/system/", "/product/", "/vendor/", "/odm/", "/apex/"]
        // 先收集（包名, apk路径, 是否系统），体积稍后批量补
        var collected: [(pkg: String, apk: String, isSystem: Bool)] = []
        var seen = Set<String>()
        for rawLine in result.stdout.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            // 形如：package:/data/app/.../base.apk=com.example.app
            guard line.hasPrefix("package:") else { continue }
            let body = line.dropFirst("package:".count)
            guard let eq = body.lastIndex(of: "=") else { continue }
            let apk = String(body[body.startIndex..<eq])
            let pkg = String(body[body.index(after: eq)...])
            guard !pkg.isEmpty, !seen.contains(pkg) else { continue }
            seen.insert(pkg)
            let isSystem = systemPrefixes.contains { apk.hasPrefix($0) }
            collected.append((pkg, apk, isSystem))
        }

        // 批量取体积：优先 stat（精确字节），失败回退 du -k（块 × 1024）
        // Android 7 的 toybox du 不支持 -b，但 stat -c '%s %n' 可用
        let sizeByApk = collected.isEmpty
            ? [:]
            : bulkApkSizes(adb, serial: serial, apks: collected.map(\.apk))

        return collected.map {
            AndroidApp(packageName: $0.pkg, isSystem: $0.isSystem,
                       sizeBytes: sizeByApk[$0.apk],
                       apkPath: $0.apk)
        }.sorted { $0.packageName.localizedCaseInsensitiveCompare($1.packageName) == .orderedAscending }
    }

    /// 批量获取 apk 体积（字节）。先试 `stat -c '%s %n'`，返回非空且能解析出条目即用；
    /// 否则回退 `du -k`（×1024 转字节）。返回 apk 路径 -> 字节数。
    private static func bulkApkSizes(
        _ adb: String, serial: String, apks: [String]
    ) -> [String: Int64] {
        guard !apks.isEmpty else { return [:] }
        let quoted = apks.map { quotedShellPath($0) }.joined(separator: " ")

        // 方案 A：stat -c '%s %n'（精确字节，含空格路径安全）
        if let r = try? runProcess(
                adb, ["-s", serial, "shell", "stat -c '%s %n' \(quoted) 2>/dev/null"]),
           r.exitCode == 0 || !r.stdout.isEmpty {
            var sizes: [String: Int64] = [:]
            for rawLine in r.stdout.split(separator: "\n") {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                guard let sp = line.firstIndex(of: " ") else { continue }
                let bytes = Int64(line[..<sp])
                let path = String(line[line.index(after: sp)...])
                guard let bytes, !path.isEmpty else { continue }
                sizes[path] = bytes
            }
            if !sizes.isEmpty { return sizes }
        }

        // 方案 B：du -k（1024 字节块）× 1024 近似字节
        var sizes: [String: Int64] = [:]
        if let r = try? runProcess(
                adb, ["-s", serial, "shell", "du -k \(quoted) 2>/dev/null"]) {
            for rawLine in r.stdout.split(separator: "\n") {
                let fields = rawLine.trimmingCharacters(in: .whitespaces)
                    .split(separator: "\t", maxSplits: 1)
                guard fields.count == 2, let kb = Int64(fields[0]) else { continue }
                let path = fields[1].trimmingCharacters(in: .whitespaces)
                sizes[path] = kb * 1024
            }
        }
        return sizes
    }

    /// 卸载应用（对普通应用无需 root）。返回是否成功。
    static func uninstallApp(_ adb: String, serial: String, packageName: String) -> Bool {
        let r = try? runProcess(adb, ["-s", serial, "uninstall", packageName])
        guard let r else { return false }
        // adb uninstall 成功时 stdout 为 "Success"
        return r.exitCode == 0 && r.stdout.lowercased().contains("success")
    }

    /// 解析 `dumpsys package <pkg>` 输出，提取版本、SDK、权限信息。
    /// Android 7 输出格式（实测 391QYECD2229J）：
    ///   versionCode=36 minSdk=36 targetSdk=36
    ///   versionName=16
    ///   android.permission.XXX
    /// 字段缺失时留 nil，调用方展示「—」。
    /// label 通过本机 aapt（如果安装了 Android SDK build-tools）提取应用名，
    /// aapt 不存在或失败时留 nil，调用方回退到包名。
    static func apkDetails(adb: String, serial: String,
                            package: String) -> ApkDetails? {
        let r = try? runProcess(adb, ["-s", serial, "shell",
                                       "dumpsys", "package", package])
        guard let r, r.exitCode == 0, !r.stdout.isEmpty else { return nil }
        var d = ApkDetails()
        for line in r.stdout.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            // 同行 versionCode/minSdk/targetSdk 键值对
            if t.contains("versionCode=") {
                for pair in t.split(separator: " ") {
                    let kv = pair.split(separator: "=", maxSplits: 1)
                    guard kv.count == 2 else { continue }
                    let key = String(kv[0]); let val = String(kv[1])
                    switch key {
                    case "versionCode": d.versionCode = Int(val)
                    case "minSdk":      d.minSdk      = Int(val)
                    case "targetSdk":   d.targetSdk   = Int(val)
                    default: break
                    }
                }
            }
            // versionName（可能独立一行）
            if t.hasPrefix("versionName=") {
                d.versionName = String(t.dropFirst("versionName=".count))
                    .trimmingCharacters(in: .whitespaces)
            }
            // 权限行：形如 "android.permission.INTERNET"
            if t.hasPrefix("android.permission.") {
                d.permissions.append(t)
            }
        }
        // 可选：应用名（label）需要 pull APK + aapt，会拖慢响应。
        // 这里不提取，标题回退到包名，响应 < 200ms。
        return d
    }

    /// 从 APK 提取应用名（label）。先 adb pull 到临时目录，再调本机 aapt dump badging。
    /// aapt 不存在（无 Android SDK）或解析失败时返回 nil，调用方回退到包名。
    static func extractApkLabel(adb: String, serial: String,
                                 package: String) -> String? {
        // 1) 本机有无 aapt（可选依赖）
        guard let aaptPath = findLocalAapt() else { return nil }
        // 2) 从设备获取 APK 路径
        guard let pathR = try? runProcess(adb, ["-s", serial, "shell", "pm", "path", package]),
              pathR.exitCode == 0 else { return nil }
        let apkPath = pathR.stdout
            .split(separator: "\n")
            .first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines)
                            .replacingOccurrences(of: "package:", with: "") }
        guard let apkPath, !apkPath.isEmpty else { return nil }
        // 3) 下载到临时目录
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macdroid-detail-\(UUID().uuidString)")
        let localApk = tmpDir.appendingPathComponent("app.apk")
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let pull = try? runProcess(adb, ["-s", serial, "pull", apkPath, localApk.path])
        guard let pull, pull.exitCode == 0, FileManager.default.fileExists(atPath: localApk.path) else { return nil }
        // 4) aapt dump badging 提取默认 label
        let badging = try? runProcess(aaptPath, ["dump", "badging", localApk.path])
        guard let badging, badging.exitCode == 0 else { return nil }
        for line in badging.stdout.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("application-label:") {
                let label = t.dropFirst("application-label:".count)
                    .trimmingCharacters(in: CharacterSet(charactersIn: " '"))
                return label.isEmpty ? nil : label
            }
        }
        return nil
    }

    /// 查找本机 aapt（仅用于提取应用名，可选依赖）。常见路径：
    /// ~/Library/Android/sdk/build-tools/*/aapt
    /// aapt2 不适合 dump badging，优先 aapt。
    private static func findLocalAapt() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let sdkRoot = home.appendingPathComponent("Library/Android/sdk/build-tools")
        guard let versions = try? FileManager.default.contentsOfDirectory(
            at: sdkRoot, includingPropertiesForKeys: nil) else { return nil }
        // 取版本号最大的 aapt（字符串排序在主版本相同时仍可靠，跨大版本可能错，但这里只是可选增强）
        let candidates = versions
            .map { $0.appendingPathComponent("aapt") }
            .filter { FileManager.default.isExecutableFile(atPath: $0.path) }
            .sorted { $0.path > $1.path }
        return candidates.first?.path
    }

    /// 解析 toybox/busybox `ls -la` 输出
    static func parseLS(_ output: String) -> [FileEntry] {
        var entries: [FileEntry] = []
        for rawLine in output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let first = line.first, "dl-".contains(first) else { continue }
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
                .map(String.init)
            // perms links owner group size date time name...
            guard fields.count >= 8 else { continue }
            let isDir = first == "d"
            let isLink = first == "l"
            var name = fields[7...].joined(separator: " ")
            if isLink, let range = name.range(of: " -> ") {
                name = String(name[..<range.lowerBound])
            }
            guard !name.isEmpty, name != ".", name != ".." else { continue }
            entries.append(FileEntry(
                name: name,
                isDirectory: isDir,
                isSymlink: isLink,
                size: Int64(fields[4]),
                modified: ISODateParser.parse(fields[5] + " " + fields[6])
            ))
        }
        return entries
    }
}

enum ISODateParser {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    static func parse(_ text: String) -> Date? {
        formatter.date(from: text)
    }
}// MARK: - 传输进程（伪终端，获取 adb 实时进度）

struct TransferOutcome {
    let exitCode: Int32
    let output: String
}

/// adb 仅在 stderr 是 TTY 时输出 `[ xx%]` 进度行；用 openpty 提供伪终端。
/// stdout/stderr 合并到同一读取源，避免双管道死锁。调用方须在后台线程调用。
func runTransferProcess(
    _ launchPath: String,
    _ arguments: [String],
    onLine: @escaping (String) -> Void
) throws -> TransferOutcome {
    var master: Int32 = -1
    var slave: Int32 = -1
    var ws = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
    let usePTY = openpty(&master, &slave, nil, nil, &ws) == 0

    let process = Process()
    process.executableURL = URL(fileURLWithPath: launchPath)
    process.arguments = arguments

    let readHandle: FileHandle
    if usePTY {
        let sink = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
        process.standardOutput = sink
        process.standardError = sink
        try process.run()
        close(slave)
        readHandle = FileHandle(fileDescriptor: master, closeOnDealloc: true)
    } else {
        // 回退：无伪终端时 adb 不输出进度行，仅有最终摘要
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        readHandle = pipe.fileHandleForReading
    }

    var text = ""
    var pending = ""
    while true {
        let data = readHandle.availableData
        if data.isEmpty { break }
        pending += String(decoding: data, as: UTF8.self)
        while let idx = pending.firstIndex(where: { $0 == "\r" || $0 == "\n" }) {
            let line = String(pending[..<idx])
            pending.removeSubrange(pending.startIndex...idx)
            if !line.isEmpty {
                text += line + "\n"
                onLine(line)
            }
        }
    }
    if !pending.isEmpty {
        text += pending + "\n"
        onLine(pending)
    }
    process.waitUntilExit()
    return TransferOutcome(exitCode: process.terminationStatus, output: text)
}

func parsePercent(_ line: String) -> Int? {
    guard line.hasPrefix("["), let close = line.firstIndex(of: "]") else { return nil }
    let inner = line[line.index(after: line.startIndex)..<close]
    let digits = inner.trimmingCharacters(in: .whitespaces)
        .replacingOccurrences(of: "%", with: "")
    return Int(digits)
}

// MARK: - 传输队列

enum TransferDirection {
    case upload    // Mac -> Android (adb push)
    case download  // Android -> Mac (adb pull)
}

enum TransferState {
    case queued, running, done, failed
}

struct TransferItem: Identifiable {
    let id = UUID()
    let direction: TransferDirection
    let name: String
    let sourcePath: String
    let destPath: String
    let adb: String
    let serial: String
    let totalBytes: Int64
    let isDirectory: Bool
    var state: TransferState = .queued
    var progress: Double?
    var message: String?
}

/// 源文件/目录总字节数（目录递归求和），用作进度分母
func sourceTotalBytes(_ path: String) -> Int64 {
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return 0 }
    if !isDir.boolValue {
        let attrs = try? fm.attributesOfItem(atPath: path)
        return (attrs?[.size] as? Int64) ?? 0
    }
    var total: Int64 = 0
    if let en = fm.enumerator(at: URL(fileURLWithPath: path),
                              includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey]) {
        for case let url as URL in en {
            let v = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            if v?.isDirectory != true { total += Int64(v?.fileSize ?? 0) }
        }
    }
    return total
}

@MainActor
final class TransferManager: ObservableObject {
    @Published var items: [TransferItem] = []
    /// 单个传输完成后回调（方向, 目标目录），用于刷新对应面板
    var onComplete: ((TransferDirection, String) -> Void)?
    private var running = false

    var activeCount: Int {
        items.filter { $0.state == .queued || $0.state == .running }.count
    }

    func enqueue(_ newItems: [TransferItem]) {
        items.append(contentsOf: newItems)
        pump()
    }

    func clearFinished() {
        items.removeAll { $0.state == .done || $0.state == .failed }
    }

    /// 串行执行：同一时刻只跑一个 adb 传输，其余排队
    private func pump() {
        guard !running, let idx = items.firstIndex(where: { $0.state == .queued }) else { return }
        running = true
        items[idx].state = .running
        let item = items[idx]
        let args = item.direction == .upload
            ? ["-s", item.serial, "push", item.sourcePath, item.destPath]
            : ["-s", item.serial, "pull", item.sourcePath, item.destPath]

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var outcome: TransferOutcome?
            var thrown: String?
            let doneFlag = ProgressFlag()
            // adb 37.x 不输出百分比进度行：轮询目标端已写入大小 / 源总大小 计算真实进度
            let poller = DispatchQueue.global(qos: .utility)
            poller.async {
                let destFile = (item.destPath as NSString)
                    .appendingPathComponent(item.name)
                while !doneFlag.value {
                    var written: Int64 = 0
                    if item.direction == .download {
                        // 本地端：文件取属性大小，目录递归求和（含已写入的部分文件）
                        written = sourceTotalBytes(destFile)
                    } else if item.isDirectory {
                        // 设备端目录：stat 只返回 inode 大小，须递归求和已写入字节
                        written = ADB.remoteTotalBytes(
                            item.adb, serial: item.serial, path: destFile, isDirectory: true)
                    } else {
                        // 设备端单文件：stat -c %s 查已写入大小；路径经 shell 转义，
                        // 避免含空格/非 ASCII 的文件名被拆断导致进度一直为 0。
                        written = remoteFileWrittenBytes(
                            item.adb, serial: item.serial, path: destFile) ?? 0
                    }
                    if item.totalBytes > 0, written > 0 {
                        let frac = min(0.99, Double(written) / Double(item.totalBytes))
                        DispatchQueue.main.async {
                            guard let self,
                                  let i = self.items.firstIndex(where: { $0.id == item.id }),
                                  self.items[i].state == .running
                            else { return }
                            self.items[i].progress = max(self.items[i].progress ?? 0, frac)
                        }
                    }
                    Thread.sleep(forTimeInterval: 0.5)
                }
            }
            do {
                outcome = try runTransferProcess(item.adb, args) { line in
                    // 兼容旧版 adb 的 [ xx%] 进度行
                    guard let pct = parsePercent(line) else { return }
                    DispatchQueue.main.async {
                        guard let self,
                              let i = self.items.firstIndex(where: { $0.id == item.id })
                        else { return }
                        self.items[i].progress = Double(pct) / 100
                    }
                }
            } catch {
                thrown = error.localizedDescription
            }
            doneFlag.value = true
            DispatchQueue.main.async {
                guard let self else { return }
                if let i = self.items.firstIndex(where: { $0.id == item.id }) {
                    if let outcome, outcome.exitCode == 0 {
                        self.items[i].state = .done
                        self.items[i].progress = 1
                        self.items[i].message = outcome.output
                            .split(separator: "\n").last.map(String.init) ?? L.s("status.done")
                    } else {
                        self.items[i].state = .failed
                        self.items[i].message = thrown ?? outcome?.output
                            .split(separator: "\n")
                            .last { !$0.hasPrefix("[") }
                            .map(String.init) ?? L.s("transfer.failed")
                    }
                }
                self.running = false
                // destPath 即目标目录本身，完成后刷新停留于该目录的面板
                self.onComplete?(item.direction, item.destPath)
                self.pump()
            }
        }
    }
}

/// 跨线程停止标志（轮询线程用）
final class ProgressFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); _value = newValue; lock.unlock() }
    }
}

// MARK: - Android 应用管理

/// 设备上已安装应用的最小信息（包名 + 是否系统应用 + apk 体积 + apk 路径）
struct AndroidApp: Identifiable {
    let packageName: String
    let isSystem: Bool
    /// apk 体积（取不到时为 nil，UI 显示「—」）
    var sizeBytes: Int64?
    /// 设备上的 apk 路径（导出 APK 时用，取不到时为 nil）
    var apkPath: String?
    var id: String { packageName }
}

/// APK 详情（dumpsys package 解析结果）
struct ApkDetails {
    var label: String?       // 应用名（从 aapt dump badging 提取，取不到时 nil）
    var versionName: String?
    var versionCode: Int?
    var minSdk: Int?
    var targetSdk: Int?
    var permissions: [String] = []
}

/// Android 面板的视图模式：文件浏览 / 应用管理
enum AndroidPaneMode: String, CaseIterable {
    case files
    case apps
}

/// 应用列表排序字段
enum AppSortField {
    case name   // 包名
    case type   // 系统/第三方
    case size   // apk 体积
}

// MARK: - 设备状态

enum DeviceStatus: Equatable {
    case detecting
    case adbMissing
    case noDevice
    case unauthorized(String)
    case connected(String)
    case adbPathInvalid
    case error(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    /// 需要在 Android 栏展示安装/配置引导的状态
    var needsSetupGuide: Bool {
        switch self {
        case .adbMissing, .adbPathInvalid: return true
        default: return false
        }
    }

    var pillText: String {
        switch self {
        case .detecting: return L.s("device.detecting")
        // adb 缺失/路径无效由头部的 adb 胶囊表达，这里只说设备连接状态，避免文案重复
        case .adbMissing, .adbPathInvalid: return L.s("device.disconnected")
        case .noDevice: return L.s("device.disconnected")
        case .unauthorized: return L.s("device.unauthorized")
        case .connected(let label): return L.f("device.connectedFormat", label)
        case .error: return L.s("device.error")
        }
    }

    var pillColor: Color {
        switch self {
        case .connected: return .green
        case .detecting: return .secondary
        case .noDevice, .adbMissing: return .secondary
        case .unauthorized, .error, .adbPathInvalid: return .orange
        }
    }
}

// MARK: - 应用状态

@MainActor
final class AppModel: ObservableObject {
    /// 菜单命令与主界面共享同一实例
    static let shared = AppModel()

    /// 界面语言。切换后立即生效并持久化；languageRevision 自增用于强制重建视图
    /// （SwiftUI 不会因 Bundle 变化自动重绘）。
    @Published var language: AppLanguage = AppLanguage.saved {
        didSet {
            guard language != oldValue else { return }
            UserDefaults.standard.set(language.rawValue, forKey: "AppLanguage")
            L.apply(language)
            languageRevision = L.revision
            NotificationCenter.default.post(name: .macDroidLanguageChanged, object: nil)
        }
    }
    @Published var languageRevision = 0

    /// 安装引导的展开状态。安装 adb 属低频操作，默认收起；
    /// 检测到 adb 缺失/路径失效时自动展开，保证需要时可见。
    @Published var guideExpanded = false

    // Mac 侧
    @Published var macPath: String
    @Published var macEntries: [FileEntry] = []
    @Published var macLoading = false
    @Published var macError: ADBError?
    /// Mac 所在卷的容量
    @Published var macStorage: StorageInfo?
    /// Mac 主机概况（CPU / 内存），启动时采集一次
    @Published var macInfo: MacDeviceInfo?
    /// Android 存储与设备概况
    @Published var androidStorage: StorageInfo?
    @Published var androidInfo: AndroidDeviceInfo?

    // Android 侧
    @Published var androidPath = "/sdcard/"
    @Published var androidEntries: [FileEntry] = []
    @Published var androidLoading = false
    @Published var androidError: ADBError?
    @Published var deviceStatus: DeviceStatus = .detecting {
        didSet {
            // 折叠联动放在这里，覆盖所有赋值路径（refreshAndroid / loadAndroid / 启动）。
            // adb 缺失或路径失效时自动展开引导，恢复正常后收起。
            guard deviceStatus != oldValue else { return }
            if deviceStatus.needsSetupGuide {
                guideExpanded = true
            } else if case .connected = deviceStatus {
                guideExpanded = false
            }
            // 连接建立时拉取存储/设备概况；断开则清空
            if deviceStatus.isConnected {
                refreshAndroidInfo()
                // 处于应用视图时，重连后自动刷新应用列表
                if androidPaneMode == .apps {
                    refreshAndroidApps()
                }
            } else {
                androidStorage = nil
                androidInfo = nil
                androidApps = []
            }
        }
    }

    // MARK: 连接指示：有线（USB）/ 无线（ip:port）分开显示

    /// USB 有线在线（adb devices 中存在 state=device 的非网络 serial）
    @Published var usbConnected = false
    /// USB 设备在场但未授权 / offline
    @Published var usbUnauthorized = false
    /// 无线（ip:port）在线
    @Published var wirelessConnected = false
    /// 在线 USB 设备的型号名（胶囊已连接后显示设备名而非「USB」）
    @Published var usbDeviceName: String? = nil

    /// 双通道连接状态快照
    struct DevicePresence: Equatable {
        var usb = false
        var unauthorized = false
        var wireless = false
        var usbName: String? = nil
        /// 在线（state=device）的设备清单，按 adb devices 顺序
        var online: [ConnectedDevice] = []
    }

    /// 从 adb devices 快照计算双通道状态
    static func devicePresence(_ devices: [ADBDevice]) -> DevicePresence {
        let usbDevice = devices.first { !$0.serial.contains(":") && $0.state == "device" }
        let unauthorized = devices.contains {
            !$0.serial.contains(":") && ($0.state == "unauthorized" || $0.state == "offline")
        }
        let wireless = devices.contains { $0.serial.contains(":") && $0.state == "device" }
        let online = devices.filter { $0.state == "device" }.map {
            ConnectedDevice(serial: $0.serial, model: $0.model)
        }
        return DevicePresence(usb: usbDevice != nil, unauthorized: unauthorized,
                              wireless: wireless,
                              usbName: usbDevice?.model?.replacingOccurrences(of: "_", with: " "),
                              online: online)
    }

    private func applyDevicePresence(_ p: DevicePresence) {
        usbConnected = p.usb
        usbUnauthorized = p.unauthorized
        wirelessConnected = p.wireless
        usbDeviceName = p.usb ? p.usbName : nil
        onlineDevices = p.online
        // 当前设备：preferredSerial 在列则用它，否则仅一台在线时就是它
        if let pref = ADB.preferredSerial, p.online.contains(where: { $0.serial == pref }) {
            activeDeviceSerial = pref
        } else if p.online.count == 1 {
            activeDeviceSerial = p.online[0].serial
        } else {
            activeDeviceSerial = nil
        }
    }

    /// 当前在线设备清单（USB 与无线同时在列时可切换）
    @Published var onlineDevices: [ConnectedDevice] = []
    /// 右侧 Android 面板当前指向的设备 serial
    @Published var activeDeviceSerial: String? = nil

    /// 切换 Android 面板使用的设备（多设备在线时由切换菜单调用）。
    /// 写入 preferredSerial 持久化，失效缓存并重新加载列表。
    func selectAndroidDevice(_ serial: String) {
        guard serial != ADB.preferredSerial else { return }
        ADB.preferredSerial = serial
        UserDefaults.standard.set(serial, forKey: "SelectedDeviceSerial")
        DeviceCache.shared.invalidate()
        refreshAndroid()
        let name = onlineDevices.first { $0.serial == serial }?.displayName ?? serial
        showToast(L.f("device.switchedFormat", name))
    }

    private var presenceTimer: Timer?
    private var presenceInFlight = false

    /// 启动连接状态轮询（2s 一次 adb devices）：拔插 USB / 无线掉线后圆点及时更新；
    /// 在线状态翻转（有↔无、未授权变化）时走 refreshAndroid 同步完整状态。
    func startDevicePresencePolling() {
        guard presenceTimer == nil else { return }
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.pollDevicePresence()
        }
        RunLoop.main.add(t, forMode: .common)
        presenceTimer = t
    }

    private func pollDevicePresence() {
        guard !presenceInFlight else { return }
        guard let adb = ADB.findExecutable() else {
            if usbConnected || usbUnauthorized || wirelessConnected {
                applyDevicePresence(DevicePresence())
            }
            return
        }
        presenceInFlight = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let devices = (try? ADB.listDevices(adb)) ?? []
            DispatchQueue.main.async {
                guard let self else { return }
                self.presenceInFlight = false
                let old = DevicePresence(usb: self.usbConnected,
                                         unauthorized: self.usbUnauthorized,
                                         wireless: self.wirelessConnected)
                let p = Self.devicePresence(devices)
                self.applyDevicePresence(p)
                let wasAny = old.usb || old.wireless
                let nowAny = p.usb || p.wireless
                // 在线/未授权状态翻转 → 完整刷新（同步 deviceStatus、列表、底部信息）
                if wasAny != nowAny || old.unauthorized != p.unauthorized {
                    self.refreshAndroid()
                }
            }
        }
    }

    // 选择与传输
    @Published var macSelection = Set<String>()
    @Published var androidSelection = Set<String>()
    let transfers = TransferManager()

    // Android 应用管理（最小可用版）
    /// Android 面板视图模式：文件浏览 / 应用管理，默认文件
    @Published var androidPaneMode: AndroidPaneMode = .files
    /// 应用视图搜索框文本
    @Published var appsSearchText = ""
    @Published var androidApps: [AndroidApp] = []
    @Published var androidAppsLoading = false
    /// 应用列表排序字段与方向（@State 在 CLT 工具链不可用，放模型）
    @Published var appSortField: AppSortField = .name
    @Published var appSortAscending = true

    /// 文件视图按体积排序（两侧独立）。nil = 默认顺序（ls/Finder 原始序）。
    /// 点 Size 表头三态循环：默认 → 降序（大文件在前）→ 升序 → 默认；
    /// 文件夹恒排顶部（不算体积）。
    @Published var macSizeSortAscending: Bool? = nil
    @Published var androidSizeSortAscending: Bool? = nil

    /// 三态循环：默认(nil) → 降序(false) → 升序(true) → 默认(nil)。
    /// 第三击回到默认顺序（目录原始序），箭头消失——排序可完全撤销。
    func toggleMacSizeSort() {
        switch macSizeSortAscending {
        case nil:   macSizeSortAscending = false   // 首次：降序，大文件在前
        case false: macSizeSortAscending = true    // 再点：升序
        case true:  macSizeSortAscending = nil     // 第三击：回默认
        }
        reloadMacEntries()
    }

    func toggleAndroidSizeSort() {
        switch androidSizeSortAscending {
        case nil:   androidSizeSortAscending = false
        case false: androidSizeSortAscending = true
        case true:  androidSizeSortAscending = nil
        }
        reloadAndroidEntries()
    }

    /// 文件列表按体积排序：文件夹恒排顶部（不算体积，内部按名称序），
    /// 文件按 size 升/降序；同体积按名称稳定排序。nil 时保持原顺序。
    private func sortedBySize(_ entries: [FileEntry], ascending: Bool?) -> [FileEntry] {
        guard let ascending else { return entries }
        return entries.sorted { a, b in
            // 文件夹恒排顶部（不做文件夹体积计算），内部按名称序；
            // 升降序只作用于文件区。
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            if a.isDirectory {
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
            switch (a.size, b.size) {
            case let (x?, y?):
                if x != y { return ascending ? x < y : x > y }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            case (_?, nil): return true    // 有体积的在前，无体积文件沉底
            case (nil, _?): return false
            case (nil, nil):
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
    }
    /// 仅显示第三方（User）安装的应用
    @Published var showUserAppsOnly = false
    /// 应用卸载/启动的进行中状态（按包名标记，避免重复点击）
    @Published var busyAppPackages = Set<String>()

    /// Mac 侧是否显示隐藏文件（点开头条目），默认关闭，选择持久化
    @Published var showHiddenFiles: Bool = UserDefaults.standard.bool(forKey: "ShowHiddenFiles") {
        didSet {
            guard showHiddenFiles != oldValue else { return }
            UserDefaults.standard.set(showHiddenFiles, forKey: "ShowHiddenFiles")
            reloadMacEntries()
            reloadAndroidEntries()
        }
    }
    /// 保留未过滤的原始条目，切换开关时无需重新读盘
    private var macAllEntries: [FileEntry] = []
    private var androidAllEntries: [FileEntry] = []

    private var macToken = UUID()
    private var androidToken = UUID()
    private var detectToken = UUID()
    private var androidAppsToken = UUID()

    init() {
        let defaults = UserDefaults.standard
        let fm = FileManager.default
        // 恢复上次浏览的目录（主流文件管理器行为）；Mac 路径失效时回退 home
        if let saved = defaults.string(forKey: "LastMacPath"),
           fm.fileExists(atPath: saved) {
            macPath = saved
        } else {
            macPath = fm.homeDirectoryForCurrentUser.path
        }
        if let saved = defaults.string(forKey: "LastAndroidPath"), !saved.isEmpty {
            androidPath = saved
        }
        // 恢复上次的无线连接偏好（adb 仍记得该设备时直接可用；不在列则回退常规解析）
        // 手动切换过设备（SelectedDeviceSerial）优先；否则回退到无线地址
        if let selected = defaults.string(forKey: "SelectedDeviceSerial"), !selected.isEmpty {
            ADB.preferredSerial = selected
        } else if let saved = defaults.string(forKey: "WirelessAddress"), !saved.isEmpty {
            ADB.preferredSerial = saved
        }
        loadSavedWirelessDevices()
        transfers.onComplete = { [weak self] direction, destDir in
            guard let self else { return }
            switch direction {
            case .upload:
                // 上传完成：若设备面板正停留在目标目录，刷新它
                if self.androidPath == destDir || self.androidPath == destDir + "/" {
                    self.refreshAndroid()
                }
                self.refreshAndroidInfo()   // 容量已变化
            case .download:
                // 下载完成：若 Mac 面板正停留在目标目录，刷新它
                if self.macPath == destDir {
                    self.refreshMac()
                }
                self.refreshMacStorage()
            }
        }
        refreshMac()
        refreshAndroid()
        startDevicePresencePolling()
        // 采集本机概况（CPU / 内存），供 Mac 栏底部信息行显示
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let info = ADB.collectMacDeviceInfo()
            DispatchQueue.main.async { self?.macInfo = info }
        }
    }

    // MARK: 传输

    func uploadSelection() {
        let selected = macEntries.filter { macSelection.contains($0.name) }
        guard !selected.isEmpty else { return }
        guard deviceStatus.isConnected else {
            presentAlert(L.s("device.disconnected"), L.s("error.connectDevice"))
            return
        }
        guard let adb = ADB.findExecutable(),
              let device = try? ADB.resolveDevice(adb) else {
            presentAlert(L.s("error.deviceUnavailable"), L.s("error.refreshRetry"))
            return
        }
        let destDir = androidPath.hasSuffix("/") ? androidPath : androidPath + "/"
        let existing = Set(androidEntries.map(\.name))
        let collisions = selected.map(\.name).filter { existing.contains($0) }
        if !collisions.isEmpty {
            let preview = collisions.prefix(5).joined(separator: L.s("delete.nameSeparator"))
            let more = collisions.count > 5 ? L.f("overwrite.moreFormat", collisions.count) : ""
            guard confirmOverwrite(
                L.f("overwrite.deviceFormat", preview, more))
            else { return }
        }
        let items = selected.map { entry in
            TransferItem(
                direction: .upload, name: entry.name,
                sourcePath: joinPath(macPath, entry.name),
                destPath: destDir, adb: adb, serial: device.serial,
                totalBytes: sourceTotalBytes(joinPath(macPath, entry.name)),
                isDirectory: entry.isDirectory)
        }
        transfers.enqueue(items)
    }

    func downloadSelection() {
        let selected = androidEntries.filter { androidSelection.contains($0.name) }
        guard !selected.isEmpty else { return }
        guard deviceStatus.isConnected else {
            presentAlert(L.s("device.disconnected"), L.s("error.connectDevice"))
            return
        }
        guard let adb = ADB.findExecutable(),
              let device = try? ADB.resolveDevice(adb) else {
            presentAlert(L.s("error.deviceUnavailable"), L.s("error.refreshRetry"))
            return
        }
        let existing = Set(macEntries.map(\.name))
        let collisions = selected.map(\.name).filter { existing.contains($0) }
        if !collisions.isEmpty {
            let preview = collisions.prefix(5).joined(separator: L.s("delete.nameSeparator"))
            let more = collisions.count > 5 ? L.f("overwrite.moreFormat", collisions.count) : ""
            guard confirmOverwrite(
                L.f("overwrite.macFormat", preview, more))
            else { return }
        }
        let items = selected.map { entry in
            TransferItem(
                direction: .download, name: entry.name,
                sourcePath: joinPath(androidPath, entry.name),
                destPath: macPath, adb: adb, serial: device.serial,
                totalBytes: ADB.remoteTotalBytes(
                    adb, serial: device.serial,
                    path: joinPath(androidPath, entry.name),
                    isDirectory: entry.isDirectory),
                isDirectory: entry.isDirectory)
        }
        transfers.enqueue(items)
    }

    private func confirmOverwrite(_ text: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L.s("overwrite.title")
        alert.informativeText = text
        alert.addButton(withTitle: L.s("action.overwrite"))
        alert.addButton(withTitle: L.s("action.cancel"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func presentAlert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: L.s("action.ok"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: 新建文件夹 / 删除

    func createMacFolder() {
        guard let name = promptFolderName(existing: Set(macEntries.map(\.name))) else { return }
        let path = joinPath(macPath, name)
        do {
            try FileManager.default.createDirectory(
                atPath: path, withIntermediateDirectories: false)
            refreshMac()
        } catch {
            presentAlert(L.s("error.createFolder"), error.localizedDescription)
        }
    }

    func createAndroidFolder() {
        guard deviceStatus.isConnected else {
            presentAlert(L.s("device.disconnected"), L.s("error.connectDevice"))
            return
        }
        guard let name = promptFolderName(existing: Set(androidEntries.map(\.name))) else { return }
        guard let adb = ADB.findExecutable(),
              let device = try? ADB.resolveDevice(adb) else {
            presentAlert(L.s("error.deviceUnavailable"), L.s("error.refreshRetry"))
            return
        }
        let path = joinPath(androidPath, name)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var message: String?
            do {
                try ADB.makeDirectory(adb, serial: device.serial, path: path)
            } catch {
                message = error.localizedDescription
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let message {
                    self.presentAlert(L.s("error.createFolder"), message)
                } else {
                    self.refreshAndroid()
                }
            }
        }
    }

    func deleteMacSelection() {
        let selected = macEntries.filter { macSelection.contains($0.name) }
        guard !selected.isEmpty else { return }
        let dirCount = selected.filter { $0.isDirectory }.count
        var text = L.f("delete.itemsFormat", selected.count)
        if dirCount > 0 { text += L.f("delete.foldersFormat", dirCount) }
        text += L.s("delete.listSeparator")
            + selected.prefix(8).map(\.name).joined(separator: L.s("delete.nameSeparator"))
        if selected.count > 8 { text += L.s("delete.etc") }
        text += L.s("delete.trashRecoverable")
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L.s("delete.trashTitle")
        alert.informativeText = text
        alert.addButton(withTitle: L.s("action.moveToTrash"))
        alert.addButton(withTitle: L.s("action.cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let urls = selected.map { URL(fileURLWithPath: joinPath(macPath, $0.name)) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var failures: [String] = []
            for url in urls {
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                } catch {
                    failures.append(L.f("error.itemReasonFormat", url.lastPathComponent, error.localizedDescription))
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshMac()
                if !failures.isEmpty {
                    self.presentAlert(L.s("delete.partialFail"), failures.joined(separator: "\n"))
                }
            }
        }
    }

    /// Android 侧文件重命名：恰好选中一个条目时可用。
    /// 弹输入框（预填现名）→ 校验（非空/非法字符/同名）→ 设备端 mv → 刷新并保持选中。
    func renameAndroidSelection() {
        guard deviceStatus.isConnected else {
            presentAlert(L.s("device.disconnected"), L.s("error.connectDevice"))
            return
        }
        let selected = androidEntries.filter { androidSelection.contains($0.name) }
        guard selected.count == 1, let entry = selected.first else { return }
        guard let newName = promptRenameName(current: entry.name,
                                             existing: Set(androidEntries.map(\.name))) else { return }
        guard let adb = ADB.findExecutable(),
              let device = try? ADB.resolveDevice(adb) else {
            presentAlert(L.s("error.deviceUnavailable"), L.s("error.refreshRetry"))
            return
        }
        let from = joinPath(androidPath, entry.name)
        let to = joinPath(androidPath, newName)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var message: String?
            do {
                try ADB.rename(adb, serial: device.serial, from: from, to: to)
            } catch {
                message = error.localizedDescription
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let message {
                    self.presentAlert(L.s("rename.failed"), message)
                } else {
                    // 刷新后选中改名的条目，保持操作上下文
                    self.androidSelection = [newName]
                    self.refreshAndroid()
                }
            }
        }
    }

    /// 重命名输入弹窗：预填现名并全选，校验循环（复用新建文件夹的文案与规则）。
    /// 名称未变化时直接返回 nil（无操作，不弹错误）。
    private func promptRenameName(current: String, existing: Set<String>) -> String? {
        var lastInput = current
        var problem: String?
        while true {
            let alert = NSAlert()
            alert.messageText = L.s("action.rename")
            alert.informativeText = problem ?? L.s("rename.prompt")
            alert.addButton(withTitle: L.s("action.rename"))
            alert.addButton(withTitle: L.s("action.cancel"))
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            field.stringValue = lastInput
            alert.accessoryView = field
            NSApp.activate(ignoringOtherApps: true)
            alert.window.initialFirstResponder = field
            // 全选现名，直接输入即可替换
            field.currentEditor()?.selectAll(nil)
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            lastInput = name
            if name == current { return nil }   // 未改名：无操作
            if name.isEmpty {
                problem = L.s("newFolder.errEmpty")
                continue
            }
            if name == "." || name == ".." || name.contains("/") {
                problem = L.s("newFolder.errInvalid")
                continue
            }
            if existing.contains(name) {
                problem = L.f("newFolder.errExistsFormat", name)
                continue
            }
            return name
        }
    }

    func deleteAndroidSelection() {
        let selected = androidEntries.filter { androidSelection.contains($0.name) }
        guard !selected.isEmpty, deviceStatus.isConnected else { return }
        let dirCount = selected.filter { $0.isDirectory }.count
        var text = L.f("delete.itemsFormat", selected.count)
        if dirCount > 0 { text += L.f("delete.foldersFormat", dirCount) }
        text += L.s("delete.listSeparator")
            + selected.prefix(8).map(\.name).joined(separator: L.s("delete.nameSeparator"))
        if selected.count > 8 { text += L.s("delete.etc") }
        text += L.s("delete.irreversible")
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = L.s("delete.foreverTitle")
        alert.informativeText = text
        alert.addButton(withTitle: L.s("action.deleteForever"))
        alert.addButton(withTitle: L.s("action.cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let adb = ADB.findExecutable(),
              let device = try? ADB.resolveDevice(adb) else {
            presentAlert(L.s("error.deviceUnavailable"), L.s("error.refreshRetry"))
            return
        }
        let paths = selected.map { joinPath(androidPath, $0.name) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var message: String?
            do {
                try ADB.remove(adb, serial: device.serial, paths: paths)
            } catch {
                message = error.localizedDescription
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.refreshAndroid()
                if let message {
                    self.presentAlert(L.s("error.delete"), message)
                }
            }
        }
    }

    /// 新建文件夹弹窗：名称校验（非空、不含 /、不为 . / ..、不与现有条目重名）。
    /// 校验失败时重建弹窗并保留上次输入，避免复用已关闭的 NSAlert。
    private func promptFolderName(existing: Set<String>) -> String? {
        var lastInput = ""
        var problem: String?
        while true {
            let alert = NSAlert()
            alert.messageText = L.s("action.newFolder")
            alert.informativeText = problem ?? L.s("newFolder.prompt")
            alert.addButton(withTitle: L.s("action.create"))
            alert.addButton(withTitle: L.s("action.cancel"))
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            field.placeholderString = L.s("newFolder.placeholder")
            field.stringValue = lastInput
            alert.accessoryView = field
            NSApp.activate(ignoringOtherApps: true)
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            lastInput = name
            if name.isEmpty {
                problem = L.s("newFolder.errEmpty")
                continue
            }
            if name == "." || name == ".." || name.contains("/") {
                problem = L.s("newFolder.errInvalid")
                continue
            }
            if existing.contains(name) {
                problem = L.f("newFolder.errExistsFormat", name)
                continue
            }
            return name
        }
    }

    // MARK: 选择（单击单选 / Cmd 加选减选 / Shift 范围选）
    // 不用 List 内置 selection：行上的双击手势会吞掉内置单击选择，故手动管理。

    private var macAnchor: String?
    private var androidAnchor: String?

    func selectMac(_ entry: FileEntry) {
        macSelection = applySelection(
            entry, entries: macEntries, current: macSelection, anchor: &macAnchor)
    }

    func selectAndroid(_ entry: FileEntry) {
        androidSelection = applySelection(
            entry, entries: androidEntries, current: androidSelection, anchor: &androidAnchor)
    }

    private func applySelection(
        _ entry: FileEntry, entries: [FileEntry],
        current: Set<String>, anchor: inout String?
    ) -> Set<String> {
        var result = current
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if result.contains(entry.name) { result.remove(entry.name) }
            else { result.insert(entry.name) }
            anchor = entry.name
        } else if flags.contains(.shift), let anchor,
                  let i = entries.firstIndex(where: { $0.name == anchor }),
                  let j = entries.firstIndex(where: { $0.name == entry.name }) {
            result = Set(entries[min(i, j)...max(i, j)].map(\.name))
        } else {
            result = [entry.name]
            anchor = entry.name
        }
        return result
    }

    // MARK: Mac 侧

    func refreshMac() {
        loadMac(at: macPath)
        refreshMacStorage()
    }

    /// 读取 Mac 所在卷容量。用 ForImportantUsage（与 Finder「可用」口径一致，
    /// 计入可清除空间），取不到时回退普通可用容量。
    func refreshMacStorage() {
        let path = macPath
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let keys: [URLResourceKey] = [
                .volumeTotalCapacityKey, .volumeAvailableCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey, .volumeNameKey
            ]
            var info: StorageInfo?
            if let v = try? URL(fileURLWithPath: path).resourceValues(forKeys: Set(keys)),
               let total = v.volumeTotalCapacity {
                let avail = v.volumeAvailableCapacityForImportantUsage
                    ?? Int64(v.volumeAvailableCapacity ?? 0)
                let t = Int64(total)
                info = StorageInfo(total: t, used: max(0, t - avail),
                                   available: avail, label: v.volumeName)
            }
            DispatchQueue.main.async { self?.macStorage = info }
        }
    }

    /// 读取设备存储与概况（两次 adb 往返，约 0.2s，放后台）
    func refreshAndroidInfo() {
        guard deviceStatus.isConnected else {
            androidStorage = nil
            androidInfo = nil
            androidQuickDirs = []
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let adb = ADB.findExecutable(),
                  let dev = try? ADB.resolveDevice(adb) else { return }
            let storage = ADB.storage(adb, serial: dev.serial)
            let info = ADB.deviceInfo(adb, serial: dev.serial)
            let dirs = ADB.existingQuickDirs(adb, serial: dev.serial)
            DispatchQueue.main.async {
                guard let self, self.deviceStatus.isConnected else { return }
                self.androidStorage = storage
                self.androidInfo = info
                self.androidQuickDirs = dirs
            }
        }
    }

    /// Android 常用目录（探测确认存在后才进菜单，随设备连接/刷新更新）
    @Published var androidQuickDirs: [QuickDir] = []

    /// Mac 常用目录：固定候选按存在性过滤（iCloud 未启用时自动隐藏）。
    /// 计算属性即时求值，无需缓存——候选仅 7 个，fileExists 开销可忽略。
    var macQuickDirs: [QuickDir] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let fm = FileManager.default
        let candidates: [QuickDir] = [
            QuickDir(symbol: "arrow.down.circle", nameKey: "quick.downloads", path: home + "/Downloads"),
            QuickDir(symbol: "doc", nameKey: "quick.documents", path: home + "/Documents"),
            QuickDir(symbol: "desktopcomputer", nameKey: "quick.desktop", path: home + "/Desktop"),
            QuickDir(symbol: "photo", nameKey: "quick.pictures", path: home + "/Pictures"),
            QuickDir(symbol: "music.note", nameKey: "quick.music", path: home + "/Music"),
            QuickDir(symbol: "video", nameKey: "quick.movies", path: home + "/Movies"),
            QuickDir(symbol: "icloud", nameKey: "quick.icloud",
                     path: home + "/Library/Mobile Documents/com~apple~CloudDocs"),
        ]
        return candidates.filter { fm.fileExists(atPath: $0.path) }
    }

    func enterMacDirectory(_ entry: FileEntry) {
        guard entry.isDirectory else { return }
        loadMac(at: joinPath(macPath, entry.name))
    }

    func macGoUp() {
        guard let parent = parentPath(macPath) else { return }
        loadMac(at: parent)
    }

    /// 面包屑跳转：直接定位到指定绝对路径（同路径不重复加载）
    func navigateMac(to path: String) {
        guard path != macPath else { return }
        loadMac(at: path)
    }

    func chooseMacFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: macPath)
        panel.prompt = L.s("action.open")
        panel.message = L.s("panel.chooseFolder")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadMac(at: url.path)
    }

    /// 在 Finder 中显示：
    /// - 有选中项：在 Finder 中定位并高亮这些项（reveal 语义，会打开其所在目录）
    /// - 无选中项：直接打开当前目录本身
    ///   （activateFileViewerSelecting 对目录是“揭示”语义，会打开父目录并选中它，
    ///    因此这里必须用 open，否则用户看到的是上一级）
    /// 只操作 Mac 侧路径，不涉及设备。
    func showMacInFinder() {
        let fm = FileManager.default
        let selected = macEntries.filter { macSelection.contains($0.name) }
        if selected.isEmpty {
            guard fm.fileExists(atPath: macPath) else {
                presentAlert(L.s("error.finderUnavailable"), L.s("error.pathGone"))
                refreshMac()
                return
            }
            NSWorkspace.shared.open(URL(fileURLWithPath: macPath))
            return
        }
        let urls = selected.map { URL(fileURLWithPath: joinPath(macPath, $0.name)) }
        // 过滤已不存在的条目（例如刚被外部删除），避免 Finder 无响应
        let existing = urls.filter { fm.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else {
            presentAlert(L.s("error.finderUnavailable"), L.s("error.pathGone"))
            refreshMac()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(existing)
    }

    private func loadMac(at path: String) {
        macToken = UUID()
        let token = macToken
        macLoading = true
        macError = nil

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var entries: [FileEntry] = []
            var loadError: ADBError?
            do {
                let fm = FileManager.default
                let url = URL(fileURLWithPath: path)
                let keys: [URLResourceKey] = [
                    .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey,
                    .contentModificationDateKey, .isHiddenKey
                ]
                let urls = try fm.contentsOfDirectory(
                    at: url, includingPropertiesForKeys: keys, options: [])
                for item in urls {
                    let values = try? item.resourceValues(forKeys: Set(keys))
                    entries.append(FileEntry(
                        name: item.lastPathComponent,
                        isDirectory: values?.isDirectory ?? false,
                        isSymlink: values?.isSymbolicLink ?? false,
                        size: values?.fileSize.map(Int64.init),
                        modified: values?.contentModificationDate,
                        isHiddenFlag: values?.isHidden ?? false
                    ))
                }
            } catch {
                loadError = (error as? ADBError) ?? .underlying(error.localizedDescription)
            }
            let result = sortedEntries(entries)
            DispatchQueue.main.async {
                guard let self, self.macToken == token else { return }
                self.macPath = path
                self.macAllEntries = result
                self.macEntries = self.sortedBySize(self.visibleMacEntries(result), ascending: self.macSizeSortAscending)
                self.macSelection = []
                self.macError = loadError
                self.macLoading = false
                // 目录可能位于其他卷（如外置盘），导航后重取该卷容量
                self.refreshMacStorage()
                if loadError == nil {
                    UserDefaults.standard.set(path, forKey: "LastMacPath")
                }
            }
        }
    }

    /// 按开关过滤隐藏条目，口径与 Finder 一致：
    /// 点开头（.gradle 等）+ 带 hidden 标记（~/Library 等）
    private func visibleMacEntries(_ entries: [FileEntry]) -> [FileEntry] {
        showHiddenFiles
            ? entries
            : entries.filter { !$0.name.hasPrefix(".") && !$0.isHiddenFlag }
    }

    /// Android 侧隐藏过滤：口径与 Mac 一致（点开头 + hidden 标记）
    private func visibleAndroidEntries(_ entries: [FileEntry]) -> [FileEntry] {
        showHiddenFiles
            ? entries
            : entries.filter { !$0.name.hasPrefix(".") && !$0.isHiddenFlag }
    }

    private func reloadMacEntries() {
        macEntries = sortedBySize(visibleMacEntries(macAllEntries), ascending: macSizeSortAscending)
        // 移除已不可见条目的选中态，避免对隐藏项误操作
        let visible = Set(macEntries.map(\.name))
        macSelection = macSelection.intersection(visible)
    }

    /// Android 侧：切换隐藏开关时按缓存重算可见条目，并清掉对隐藏项的选中
    private func reloadAndroidEntries() {
        androidEntries = sortedBySize(visibleAndroidEntries(androidAllEntries), ascending: androidSizeSortAscending)
        let visible = Set(androidEntries.map(\.name))
        androidSelection = androidSelection.intersection(visible)
    }

    func toggleHiddenFiles() {
        showHiddenFiles.toggle()
    }

    var macPathDisplay: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if macPath == home { return "~" }
        if macPath.hasPrefix(home + "/") { return "~" + macPath.dropFirst(home.count) }
        return macPath
    }

    // MARK: adb 路径设置

    /// 当前生效的 adb 路径（nil = 不可用）
    @Published var adbPath: String?
    @Published var adbVersion: String?
    @Published var adbIsManual = false
    @Published var adbProblem: (key: String, path: String)?
    /// 设置窗口输入框内容
    @Published var adbPathInput: String = ADB.manualPath ?? ""
    @Published var adbValidating = false
    @Published var adbValidationMessage: String?
    /// 校验结果是否为成功（决定提示颜色，避免靠文案前缀判断）
    @Published var adbValidationOK = false

    // MARK: 主界面 adb 状态胶囊

    var adbPillText: String {
        if adbPath != nil { return L.s("adb.detected") }
        return adbIsManual ? L.s("adb.invalidPath") : L.s("adb.missing")
    }

    var adbPillColor: Color {
        if adbPath != nil { return .green }
        return adbIsManual ? .red : .secondary
    }

    /// 无线胶囊文案：1 台在线显示「设备名 (ip:port)」，多台显示「无线 N 台」；未连接显示「无线连接」
    var wirelessPillText: String {
        guard wirelessConnected else { return L.s("wireless.button") }
        let wirelessDevices = onlineDevices.filter { $0.isWireless }
        if wirelessDevices.count > 1 {
            return L.f("wireless.countFormat", wirelessDevices.count)
        }
        if let device = wirelessDevices.first {
            return "\(device.displayName) (\(device.serial))"
        }
        return wirelessAddress ?? L.s("wireless.button")
    }

    /// 重新解析 adb 并读取版本（后台执行，避免阻塞主线程）
    func refreshADBInfo() {
        let resolution = ADB.resolve()
        adbPath = resolution.path
        adbIsManual = resolution.isManual
        adbProblem = resolution.manualProblem
        adbVersion = nil
        guard let path = resolution.path else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let v = ADB.version(path)
            DispatchQueue.main.async {
                guard let self, self.adbPath == path else { return }
                self.adbVersion = v
            }
        }
    }

    /// 应用手动路径：先校验确实是 adb，再写入偏好并重新探测设备
    func applyManualADBPath(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            adbValidationMessage = L.s("settings.errEmptyPath")
            adbValidationOK = false
            return
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        adbValidating = true
        adbValidationMessage = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let fm = FileManager.default
            var failure: String?
            if !fm.fileExists(atPath: expanded) {
                failure = L.f("settings.errNotExistFormat", expanded)
            } else if !fm.isExecutableFile(atPath: expanded) {
                failure = L.f("settings.errNotExecutableFormat", expanded)
            } else if ADB.version(expanded) == nil {
                failure = L.f("settings.errNotADBFormat", expanded)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.adbValidating = false
                if let failure {
                    self.adbValidationMessage = failure
                    self.adbValidationOK = false
                    return
                }
                UserDefaults.standard.set(expanded, forKey: "ADBPathOverride")
                self.adbPathInput = expanded
                self.adbValidationMessage = L.s("settings.applied")
                self.adbValidationOK = true
                self.refreshADBInfo()
                self.refreshAndroid()
            }
        }
    }

    /// 恢复自动探测
    func resetADBPathToAuto() {
        UserDefaults.standard.removeObject(forKey: "ADBPathOverride")
        adbPathInput = ""
        adbValidationMessage = nil
        refreshADBInfo()
        refreshAndroid()
    }

    /// 用 NSOpenPanel 选择 adb 可执行文件
    func chooseADBExecutable() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.message = L.s("settings.chooseADB")
        panel.prompt = L.s("action.select")
        let current = adbPath ?? ADB.manualPath
        if let current {
            panel.directoryURL = URL(fileURLWithPath: current)
                .deletingLastPathComponent()
        }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        adbPathInput = url.path
        applyManualADBPath(url.path)
    }

    // MARK: Android 侧

    func refreshAndroid() {
        androidToken = UUID()
        detectToken = UUID()
        let token = androidToken
        let dToken = detectToken
        androidLoading = true
        androidError = nil
        deviceStatus = .detecting
        let path = androidPath.hasSuffix("/") ? androidPath : androidPath + "/"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var status: DeviceStatus = .detecting
            var entries: [FileEntry]?
            var loadError: ADBError?
            var pathFallback = false
            var presence = DevicePresence()
            var wirelessSeen: (address: String, serial: String, name: String?)? = nil
            do {
                let resolution = ADB.resolve()
                guard let adb = resolution.path else {
                    if let problem = resolution.manualProblem {
                        throw ADBError.manualPathInvalid(problem.key, problem.path)
                    }
                    throw ADBError.notInstalled
                }
                // 双通道状态快照（有线/无线分开显示用）
                presence = Self.devicePresence((try? ADB.listDevices(adb)) ?? [])
                let device = try ADB.resolveDevice(adb)
                status = .connected(device.model ?? device.serial)
                if device.serial.contains(":") {
                    // 无线设备在线：顺手记入「已保存设备」（补上旧版本没存过的记录）
                    let ident = ADB.deviceIdentity(adb, address: device.serial)
                    if let serial = ident?.serial {
                        wirelessSeen = (device.serial, serial, ident?.model ?? device.model)
                    }
                }
                do {
                    let listed = sortedEntries(
                        try ADB.listDirectory(adb, serial: device.serial, path: path))
                    if listed.count == 1, let only = listed.first,
                       only.name == (path as NSString).lastPathComponent,
                       !only.isDirectory {
                        loadError = .notDirectory(path)
                        pathFallback = true
                    } else {
                        entries = listed
                    }
                } catch {
                    // 设备已连接、仅当前目录不可读（例如记忆目录已被删除）：
                    // 保持已连接状态并回退到内部存储根目录，避免“重试仍是坏路径”的死锁
                    pathFallback = true
                    loadError = (error as? ADBError) ?? .underlying(error.localizedDescription)
                }
            } catch let error as ADBError {
                switch error {
                case .notInstalled: status = .adbMissing
                case .manualPathInvalid: status = .adbPathInvalid
                case .noDevice: status = .noDevice
                case .deviceNotReady(_, let state): status = .unauthorized(state)
                default: status = .error(error.localizedDescription)
                }
                loadError = error
            } catch {
                status = .error(error.localizedDescription)
                loadError = (error as? ADBError) ?? .underlying(error.localizedDescription)
            }
            DispatchQueue.main.async {
                guard let self, self.androidToken == token, self.detectToken == dToken
                else { return }
                self.deviceStatus = status
                self.applyDevicePresence(presence)
                if let seen = wirelessSeen {
                    self.recordWirelessDevice(serial: seen.serial, address: seen.address,
                                              name: seen.name)
                    if self.wirelessAddress == nil {
                        self.wirelessAddress = seen.address
                        self.lastWirelessAddress = seen.address
                        ADB.preferredSerial = seen.address
                        UserDefaults.standard.set(seen.address, forKey: "WirelessAddress")
                    }
                }
                self.refreshADBInfo()
                // didSet 只在状态「变化」时触发；已连接时点刷新状态不变，
                // 需在此显式重取容量/电量，否则数值不更新
                if status.isConnected { self.refreshAndroidInfo() }
                if let entries {
                    self.androidPath = path
                    self.androidAllEntries = entries
                    self.androidEntries = self.sortedBySize(self.visibleAndroidEntries(entries), ascending: self.androidSizeSortAscending)
                    self.androidSelection = []
                    self.androidError = nil
                    UserDefaults.standard.set(path, forKey: "LastAndroidPath")
                } else if pathFallback, status.isConnected, path != "/sdcard/" {
                    // 记忆目录失效：回退到内部存储根目录，用户可继续浏览
                    self.androidError = nil
                    self.loadAndroid(at: "/sdcard/")
                    return
                } else {
                    self.androidAllEntries = []
                    self.androidEntries = []
                    self.androidSelection = []
                    self.androidError = loadError
                }
                self.androidLoading = false
                // 启动后首次刷新未连上、但存有历史无线设备 → 静默自动重连一次
                // （如 IP 变了会扫描本地网段并按 serial 认回，无需再插 USB）
                if !status.isConnected, !self.didAttemptAutoReconnect,
                   !self.savedWirelessDevices.isEmpty {
                    self.didAttemptAutoReconnect = true
                    self.autoReconnectWirelessSilently()
                }
            }
        }
    }

    func enterAndroidDirectory(_ entry: FileEntry) {
        guard entry.isDirectory || entry.isSymlink, deviceStatus.isConnected else { return }
        loadAndroid(at: joinPath(androidPath, entry.name))
    }

    func androidGoUp() {
        guard let parent = parentPath(androidPath), deviceStatus.isConnected else { return }
        loadAndroid(at: parent)
    }

    /// 面包屑跳转：直接定位到设备上的指定绝对路径
    func navigateAndroid(to path: String) {
        guard deviceStatus.isConnected else { return }
        let normalized = path.hasSuffix("/") ? path : path + "/"
        guard normalized != androidPath else { return }
        loadAndroid(at: normalized)
    }

    private func loadAndroid(at path: String) {
        // 统一尾斜杠：/sdcard 等符号链接目录不带斜杠时 ls 只列链接本身
        let path = path.hasSuffix("/") ? path : path + "/"
        androidToken = UUID()
        let token = androidToken
        androidLoading = true
        androidError = nil

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var entries: [FileEntry]?
            var loadError: ADBError?
            var needsGuide = false
            do {
                let resolution = ADB.resolve()
                guard let adb = resolution.path else {
                    if let problem = resolution.manualProblem {
                        throw ADBError.manualPathInvalid(problem.key, problem.path)
                    }
                    throw ADBError.notInstalled
                }
                let device = try DeviceCache.shared.resolve(adb)
                do {
                    let listed = sortedEntries(
                        try ADB.listDirectory(adb, serial: device.serial, path: path))
                    if listed.count == 1, let only = listed.first,
                       only.name == (path as NSString).lastPathComponent,
                       !only.isDirectory {
                        loadError = .notDirectory(path)
                    } else {
                        entries = listed
                    }
                } catch {
                    // 设备在线但目标目录不可读：保留当前目录与已连接状态，仅提示原因
                    loadError = (error as? ADBError) ?? .underlying(error.localizedDescription)
                }
            } catch let error as ADBError {
                loadError = error
                if case .notInstalled = error { needsGuide = true }
                if case .manualPathInvalid = error { needsGuide = true }
            } catch {
                loadError = (error as? ADBError) ?? .underlying(error.localizedDescription)
            }
            DispatchQueue.main.async {
                guard let self, self.androidToken == token else { return }
                if needsGuide {
                    self.refreshADBInfo()
                    self.deviceStatus = ADB.manualPath == nil ? .adbMissing : .adbPathInvalid
                }
                if let entries {
                    self.androidPath = path
                    self.androidAllEntries = entries
                    self.androidEntries = self.sortedBySize(self.visibleAndroidEntries(entries), ascending: self.androidSizeSortAscending)
                    self.androidSelection = []
                    self.androidError = nil
                    UserDefaults.standard.set(path, forKey: "LastAndroidPath")
                } else {
                    self.androidAllEntries = []
                    self.androidEntries = []
                    self.androidSelection = []
                    self.androidError = loadError
                }
                self.androidLoading = false
            }
        }
    }

    // MARK: Android 应用管理

    /// 切换 Android 面板视图模式。切到应用视图时自动拉取应用列表，切走时清空搜索词。
    func switchAndroidPaneMode(_ mode: AndroidPaneMode) {
        guard mode != androidPaneMode else { return }
        androidPaneMode = mode
        appsSearchText = ""
        if mode == .apps, androidApps.isEmpty {
            refreshAndroidApps()
        }
    }

    /// 刷新设备已安装应用列表。切换到应用视图或断线重连时调用。
    func refreshAndroidApps() {
        androidAppsToken = UUID()
        let token = androidAppsToken
        guard deviceStatus.isConnected else {
            androidApps = []
            return
        }
        androidAppsLoading = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var apps: [AndroidApp] = []
            do {
                let resolution = ADB.resolve()
                guard let adb = resolution.path else {
                    throw ADBError.notInstalled
                }
                let device = try DeviceCache.shared.resolve(adb)
                apps = try ADB.listApps(adb, serial: device.serial)
            } catch {
                apps = []
            }
            DispatchQueue.main.async {
                guard let self, self.androidAppsToken == token else { return }
                self.androidApps = apps
                self.androidAppsLoading = false
            }
        }
    }

    /// 启动应用。失败时弹出提示。
    /// 切换应用列表排序字段。点同一字段翻转升降序，点新字段默认升序。
    func toggleAppSort(_ field: AppSortField) {
        if appSortField == field {
            appSortAscending.toggle()
        } else {
            appSortField = field
            appSortAscending = true
        }
    }

    /// 卸载第三方应用。系统应用不开放此操作；卸载前二次确认。
    func uninstallApp(_ app: AndroidApp) {
        guard !app.isSystem else { return }
        guard deviceStatus.isConnected else {
            presentAlert(L.s("device.disconnected"), L.s("error.connectDevice"))
            return
        }
        guard let adb = ADB.findExecutable(),
              let device = try? ADB.resolveDevice(adb) else {
            presentAlert(L.s("error.deviceUnavailable"), L.s("error.refreshRetry"))
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L.s("apps.uninstallTitle")
        alert.informativeText = L.f("apps.uninstallConfirmFormat", app.packageName)
        alert.addButton(withTitle: L.s("apps.uninstall"))
        alert.addButton(withTitle: L.s("action.cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        busyAppPackages.insert(app.packageName)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ok = ADB.uninstallApp(adb, serial: device.serial, packageName: app.packageName)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busyAppPackages.remove(app.packageName)
                if ok {
                    self.androidApps.removeAll { $0.packageName == app.packageName }
                } else {
                    self.presentAlert(
                        L.s("apps.uninstallFailed"),
                        L.f("apps.packageFormat", app.packageName))
                }
            }
        }
    }

    /// 显示 APK 详情：运行 `dumpsys package <pkg>` 解析版本/SDK/权限后弹窗展示。
    /// 需要 androidSelection 中恰好选中一个应用。
    func showAppDetails() {
        guard let adb = ADB.findExecutable(),
              let device = try? ADB.resolveDevice(adb) else {
            presentAlert(L.s("error.deviceUnavailable"), L.s("error.refreshRetry"))
            return
        }
        let selected = androidApps.filter { androidSelection.contains($0.packageName) }
        guard selected.count == 1, let app = selected.first else { return }

        busyAppPackages.insert(app.packageName)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let details = ADB.apkDetails(adb: adb, serial: device.serial,
                                         package: app.packageName)
            DispatchQueue.main.async {
                self?.busyAppPackages.remove(app.packageName)
                self?.presentAppDetails(app: app, details: details)
            }
        }
    }

    /// 复制所选应用包名到底剪贴板（底部工具栏「复制包名」按钮）。
    /// 需要恰好选中一个应用。
    func copySelectedAppPackageName() {
        let selected = androidApps.filter { androidSelection.contains($0.packageName) }
        guard selected.count == 1, let app = selected.first, !app.packageName.isEmpty else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(app.packageName, forType: .string)
    }

    /// 底部「复制包名」按钮是否可用：需要恰好选中一个应用。
    var canCopySelectedAppPackage: Bool {
        androidSelection.count == 1 &&
        androidApps.contains { androidSelection.contains($0.packageName) }
    }

    /// 展示 APK 详情弹窗。标题优先用应用名，缺失时回退包名。
    private func presentAppDetails(app: AndroidApp, details: ApkDetails?) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        // 弹窗图标：设备上真实应用图标需 pull APK 才能取，代价过高；
        // 这里统一用项目自带的 android-app.svg（与列表第三方图标一致）。
        alert.icon = AndroidAppIcon.image()
        // 标题：应用名 > 包名 > 本地化兜底
        let title = details?.label
            ?? (app.packageName.isEmpty ? L.s("apps.details.title") : app.packageName)
        alert.messageText = title
        var lines: [String] = []
        lines.append("\(L.s("apps.details.package")): \(app.packageName)")
        if let d = details {
            lines.append("\(L.s("apps.details.version")): \(d.versionName ?? "—") (code \(d.versionCode.map(String.init) ?? "—"))")
            lines.append("\(L.s("apps.details.minSdk")): \(d.minSdk.map(String.init) ?? "—")")
            lines.append("\(L.s("apps.details.targetSdk")): \(d.targetSdk.map(String.init) ?? "—")")
            if !d.permissions.isEmpty {
                lines.append("\(L.s("apps.details.permissions")) (\(d.permissions.count)):")
                for perm in d.permissions.prefix(20) {
                    lines.append("  • \(perm)")
                }
                if d.permissions.count > 20 {
                    lines.append("  … +\(d.permissions.count - 20)")
                }
            }
        } else {
            lines.append(L.s("apps.details.notAvailable"))
        }
        alert.informativeText = lines.joined(separator: "\n")
        alert.addButton(withTitle: L.s("action.ok"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    /// 导出 APK：弹出保存面板选目标位置，然后走统一的 adb pull 传输队列（带进度）。
    /// 系统应用同样可导出；apk 路径取不到时提示。
    func exportAppApk(_ app: AndroidApp) {
        guard deviceStatus.isConnected else {
            presentAlert(L.s("device.disconnected"), L.s("error.connectDevice"))
            return
        }
        guard let apkPath = app.apkPath, !apkPath.isEmpty else {
            presentAlert(L.s("apps.exportFailed"),
                         L.f("apps.exportNoPathFormat", app.packageName))
            return
        }
        guard let adb = ADB.findExecutable(),
              let device = try? ADB.resolveDevice(adb) else {
            presentAlert(L.s("error.deviceUnavailable"), L.s("error.refreshRetry"))
            return
        }
        // 文件名：<包名>.apk
        let fileName = "\(app.packageName).apk"
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileName
        panel.allowedContentTypes = []
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destDir = panel.directoryURL?.path else { return }

        let item = TransferItem(
            direction: .download, name: fileName,
            sourcePath: apkPath, destPath: destDir,
            adb: adb, serial: device.serial,
            totalBytes: app.sizeBytes ?? 0, isDirectory: false)
        transfers.enqueue([item])
    }

    // MARK: - Android 截图

    /// 截图忙碌标志：防止重复点击；工具栏按钮据此显示进度
    @Published var screenshotBusy = false

    /// 截图默认保存目录（设置 ▸ 通用可改）。nil/空 = 未设置，截图时弹保存面板。
    /// 路径已失效（目录被删/移动）时同样回退保存面板，不静默失败。
    @Published var screenshotSaveDir: String? = UserDefaults.standard.string(forKey: "ScreenshotSaveDir") {
        didSet {
            guard screenshotSaveDir != oldValue else { return }
            if let dir = screenshotSaveDir, !dir.isEmpty {
                UserDefaults.standard.set(dir, forKey: "ScreenshotSaveDir")
            } else {
                UserDefaults.standard.removeObject(forKey: "ScreenshotSaveDir")
            }
        }
    }

    /// 主界面内嵌 toast 文案（非弹窗）；nil = 不显示。
    /// 展示 3s 后自动消失；新 toast 会顶掉旧的。
    @Published var toastMessage: String? = nil
    private var toastToken = UUID()

    func showToast(_ message: String) {
        let token = UUID()
        toastToken = token
        withAnimation(.easeOut(duration: 0.2)) { toastMessage = message }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self, self.toastToken == token else { return }
            withAnimation(.easeIn(duration: 0.3)) { self.toastMessage = nil }
        }
    }

    /// 截取 Android 屏幕并保存到 Mac（设备端不留任何文件）。
    /// 已设置默认保存目录且有效 → 直接保存 + 主界面 toast 反馈（零弹窗）；
    /// 未设置或目录失效 → 弹保存面板选位置（原逻辑），成功后 Finder 中显示。
    /// 截图优先 `exec-out screencap -p` 直传（无设备端落盘，新设备最快路径）；
    /// 部分旧 ROM 会在 stdout 混入调试文本，按 PNG 魔数切片修复；
    /// 仍失败则回退「设备临时文件 + pull + 删除」，确保设备端零残留。
    func takeAndroidScreenshot() {
        guard !screenshotBusy else { return }
        guard deviceStatus.isConnected else {
            presentAlert(L.s("device.disconnected"), L.s("error.connectDevice"))
            return
        }
        guard let adb = ADB.findExecutable(),
              let device = try? ADB.resolveDevice(adb) else {
            presentAlert(L.s("error.deviceUnavailable"), L.s("error.refreshRetry"))
            return
        }

        // 文件名：Screenshot_yyyyMMdd_HHmmss.png（本地时区，补零）
        let nameFmt = DateFormatter()
        nameFmt.locale = Locale(identifier: "en_US_POSIX")
        nameFmt.dateFormat = "yyyyMMdd_HHmmss"
        let fileName = "Screenshot_\(nameFmt.string(from: Date())).png"

        // 默认目录有效 → 免弹窗直存；否则走保存面板
        let fm = FileManager.default
        var defaultDirIsDir: ObjCBool = false
        let destURL: URL
        let usedDefaultDir: Bool
        if let dir = screenshotSaveDir, !dir.isEmpty,
           fm.fileExists(atPath: dir, isDirectory: &defaultDirIsDir), defaultDirIsDir.boolValue {
            destURL = URL(fileURLWithPath: dir).appendingPathComponent(fileName)
            usedDefaultDir = true
        } else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = fileName
            panel.allowedContentTypes = [.png]
            panel.canCreateDirectories = true
            NSApp.activate(ignoringOtherApps: true)
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destURL = url
            usedDefaultDir = false
        }

        screenshotBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let png = Self.captureScreenPNG(adb: adb, serial: device.serial)
            var writeError: String? = nil
            if let png {
                do {
                    try png.write(to: destURL, options: .atomic)
                } catch {
                    writeError = error.localizedDescription
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.screenshotBusy = false
                if png == nil {
                    self.presentAlert(L.s("screenshot.failed"), L.s("screenshot.failedHint"))
                } else if let writeError {
                    self.presentAlert(L.s("screenshot.failed"), writeError)
                } else {
                    // 保存目录正是 Mac 栏当前目录时刷新，新文件立即可见
                    if destURL.deletingLastPathComponent().path == self.macPath {
                        self.refreshMac()
                    }
                    if usedDefaultDir {
                        // 免弹窗流程：主界面 toast 反馈，不打断操作
                        self.showToast(L.f("screenshot.savedFormat", destURL.lastPathComponent))
                    } else {
                        // 面板流程：Finder 中定位并高亮
                        NSWorkspace.shared.activateFileViewerSelecting([destURL])
                    }
                }
            }
        }
    }

    /// 后台线程执行：截取屏幕返回 PNG 数据；两条路径都失败返回 nil。
    private static func captureScreenPNG(adb: String, serial: String) -> Data? {
        // 路径 1：exec-out 直传（设备端零落盘）
        if let r = try? runProcessData(adb, ["-s", serial, "exec-out", "screencap", "-p"]),
           r.exitCode == 0, let png = extractPNG(from: r.stdout) {
            return png
        }
        // 路径 2：设备临时文件 + pull + 删除（兼容输出损坏的旧 ROM）
        let tmpRemote = "/data/local/tmp/.macdroid_screenshot_\(Int(Date().timeIntervalSince1970)).png"
        let tmpLocal = FileManager.default.temporaryDirectory
            .appendingPathComponent("macdroid_screenshot_\(UUID().uuidString).png")
        defer {
            // 无论成败都清理：设备临时文件 + Mac 临时文件，两端零残留
            _ = try? runProcess(adb, ["-s", serial, "shell", "rm", "-f", quotedShellPath(tmpRemote)])
            try? FileManager.default.removeItem(at: tmpLocal)
        }
        guard let cap = try? runProcess(adb, ["-s", serial, "shell", "screencap", "-p", quotedShellPath(tmpRemote)]),
              cap.exitCode == 0,
              let pull = try? runProcess(adb, ["-s", serial, "pull", tmpRemote, tmpLocal.path]),
              pull.exitCode == 0,
              let data = try? Data(contentsOf: tmpLocal),
              let png = extractPNG(from: data) else { return nil }
        return png
    }

    // MARK: - 无线连接（adb tcpip 5555 传统 TCP 调试）

    /// 无线连接忙碌标志（取 IP / tcpip / connect 进行中）
    @Published var wirelessBusy = false
    /// 当前无线连接地址（ip:port）；nil = 未启用无线
    @Published var wirelessAddress: String? = {
        let saved = UserDefaults.standard.string(forKey: "WirelessAddress") ?? ""
        return saved.isEmpty ? nil : saved
    }()

    /// 最近一次输入的无线地址（断开后保留，下次弹窗预填）
    private var lastWirelessAddress: String {
        get { UserDefaults.standard.string(forKey: "WirelessLastAddress") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "WirelessLastAddress") }
    }

    /// 曾无线连接过的设备（持久化，用于 IP 变化后的自动重连）
    private var savedWirelessDevices: [WirelessDevice] = []
    /// 启动后是否已尝试过静默自动重连（只试一次，避免反复扫描）
    private var didAttemptAutoReconnect = false

    private func loadSavedWirelessDevices() {
        guard let data = UserDefaults.standard.data(forKey: "WirelessDevices"),
              let list = try? JSONDecoder().decode([WirelessDevice].self, from: data) else { return }
        savedWirelessDevices = list
    }

    private func persistWirelessDevices() {
        if let data = try? JSONEncoder().encode(savedWirelessDevices) {
            UserDefaults.standard.set(data, forKey: "WirelessDevices")
        }
    }

    /// 记录/更新一台无线设备（serial 为硬件序列号；address 更新为最新 IP）
    private func recordWirelessDevice(serial: String, address: String, name: String?) {
        guard !serial.isEmpty else { return }
        let displayName = name?.replacingOccurrences(of: "_", with: " ")
        if let idx = savedWirelessDevices.firstIndex(where: { $0.serial == serial }) {
            savedWirelessDevices[idx].address = address
            if let displayName, !displayName.isEmpty { savedWirelessDevices[idx].name = displayName }
        } else {
            savedWirelessDevices.append(WirelessDevice(serial: serial, address: address, name: displayName))
        }
        if savedWirelessDevices.count > 8 {
            savedWirelessDevices.removeFirst(savedWirelessDevices.count - 8)
        }
        persistWirelessDevices()
    }

    /// 依次尝试重连所有已保存的无线设备：
    /// 1) 先按上次地址直连（IP 未变时最快）；
    /// 2) 尚未连上的再扫描本地网段开放 5555 端口的主机，用 ro.serialno 认回原设备
    ///    （IP 变了也能找回同一台，别的设备不会误连）。
    /// 返回所有重连成功的 (地址, 设备)，支持多台无线设备同时在线。
    private func attemptSavedWirelessReconnect(adb: String)
        -> [(address: String, device: WirelessDevice)] {
        guard !savedWirelessDevices.isEmpty else { return [] }
        var hits: [(address: String, device: WirelessDevice)] = []
        var connectedSerials = Set<String>()
        for dev in savedWirelessDevices {
            if ADB.connectTCPOnce(adb, address: dev.address) {
                _ = ADB.waitDeviceOnline(adb, serial: dev.address, timeout: 2)
                if let ident = ADB.deviceIdentity(adb, address: dev.address),
                   ident.serial == dev.serial {
                    hits.append((dev.address, dev))
                    connectedSerials.insert(dev.serial)
                    continue
                }
                ADB.disconnectTCP(adb, address: dev.address)  // 不是已存设备
            }
        }
        let remaining = savedWirelessDevices.filter { !connectedSerials.contains($0.serial) }
        if !remaining.isEmpty {
            let remainingSerials = Set(remaining.map(\.serial))
            let knownAddresses = Set(savedWirelessDevices.map(\.address))
            for host in ADB.scanSubnetForOpenPort(port: 5555) {
                let addr = "\(host):5555"
                if knownAddresses.contains(addr) { continue }
                guard ADB.connectTCPOnce(adb, address: addr) else { continue }
                _ = ADB.waitDeviceOnline(adb, serial: addr, timeout: 2)
                if let ident = ADB.deviceIdentity(adb, address: addr),
                   let serial = ident.serial, remainingSerials.contains(serial),
                   let dev = savedWirelessDevices.first(where: { $0.serial == serial }) {
                    hits.append((addr, dev))
                    connectedSerials.insert(serial)
                } else {
                    ADB.disconnectTCP(adb, address: addr)
                }
            }
        }
        return hits
    }

    /// 重连成功后的统一落地（可能多台）：记录、更新地址、刷新
    private func applyWirelessReconnect(_ hits: [(address: String, device: WirelessDevice)]) {
        guard !hits.isEmpty else { return }
        for hit in hits {
            recordWirelessDevice(serial: hit.device.serial, address: hit.address,
                                 name: hit.device.name)
        }
        if wirelessAddress == nil || !hits.contains(where: { $0.address == wirelessAddress }) {
            wirelessAddress = hits[0].address
            UserDefaults.standard.set(hits[0].address, forKey: "WirelessAddress")
        }
        lastWirelessAddress = hits[0].address
        if ADB.preferredSerial == nil {
            ADB.preferredSerial = hits[0].address
            UserDefaults.standard.set(hits[0].address, forKey: "SelectedDeviceSerial")
        }
        DeviceCache.shared.invalidate()
        refreshAndroid()
        showToast(L.f("wireless.connectedToast", hits[0].address))
    }

    /// 用户点无线按钮时的自动重连：成功直接激活（可能多台），失败弹地址输入框
    private func autoReconnectThenPrompt(adb: String) {
        wirelessBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let hits = self?.attemptSavedWirelessReconnect(adb: adb) ?? []
            DispatchQueue.main.async {
                guard let self else { return }
                self.wirelessBusy = false
                if hits.isEmpty {
                    self.promptWirelessAddress()
                } else {
                    self.applyWirelessReconnect(hits)
                }
            }
        }
    }

    /// 启动后静默自动重连（仅当无连接且有历史无线设备时触发一次）
    private func autoReconnectWirelessSilently() {
        guard let adb = ADB.findExecutable() else { return }
        wirelessBusy = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let hits = self?.attemptSavedWirelessReconnect(adb: adb) ?? []
            DispatchQueue.main.async {
                guard let self else { return }
                self.wirelessBusy = false
                if !hits.isEmpty {
                    self.applyWirelessReconnect(hits)
                }
            }
        }
    }

    /// 头部「无线连接」按钮入口：弹出动作菜单（多设备下可选择对哪台操作）
    /// - 每台 USB 设备：通过 USB 开启无线连接（adb tcpip + adb connect）
    /// - 每台在线无线设备：断开该台无线连接
    /// - 输入地址连接… / 重新连接已保存的无线设备
    /// 无任何在线设备可操作时，走原有自动重连 → 手动输入兜底。
    func wirelessButtonTapped() {
        guard !wirelessBusy else { return }
        guard let adb = ADB.findExecutable() else {
            presentAlert(L.s("wireless.failed"), L.s("error.adbMissing"))
            return
        }
        wirelessBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let devices = (try? ADB.listDevices(adb)) ?? []
            let wirelessDevices = devices.filter { $0.state == "device" && $0.serial.contains(":") }
            // 在线无线设备的硬件 serial 集合：USB 设备的 serial 就是它的 ro.serialno，
            // 据此判断「这台 USB 设备已经无线在线」，避免重复出现「通过 USB 开启无线」。
            var wirelessHardwareSerials = Set<String>()
            for w in wirelessDevices {
                if let ident = ADB.deviceIdentity(adb, address: w.serial),
                   let serial = ident.serial {
                    wirelessHardwareSerials.insert(serial)
                }
            }
            let usbInfos: [(serial: String, model: String?, ip: String?)] = devices
                .filter { $0.state == "device" && !$0.serial.contains(":") }
                .filter { !wirelessHardwareSerials.contains($0.serial) }
                .map { ($0.serial, $0.model, ADB.wirelessIPv4(adb, serial: $0.serial)) }
            let wirelessInfos: [(serial: String, model: String?)] = wirelessDevices
                .map { ($0.serial, $0.model) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.wirelessBusy = false
                self.presentWirelessMenu(adb: adb, usbDevices: usbInfos,
                                         wirelessDevices: wirelessInfos)
            }
        }
    }

    /// 无线胶囊点击后的动作菜单（NSMenu 弹出）
    private func presentWirelessMenu(adb: String,
                                     usbDevices: [(serial: String, model: String?, ip: String?)],
                                     wirelessDevices: [(serial: String, model: String?)]) {
        var items: [(title: String, action: () -> Void)] = []

        for u in usbDevices {
            let name = u.model?.replacingOccurrences(of: "_", with: " ") ?? u.serial
            items.append((L.f("wireless.fromUsbFormat", name), { [weak self] in
                guard let self else { return }
                guard let ip = u.ip else {
                    self.presentAlert(L.s("wireless.failed"), L.s("wireless.noIP"))
                    return
                }
                self.confirmWirelessFromUSB(adb: adb, usbSerial: u.serial, ip: ip,
                                            usbModel: u.model)
            }))
        }
        for w in wirelessDevices {
            let name = w.model?.replacingOccurrences(of: "_", with: " ") ?? w.serial
            items.append((L.f("wireless.disconnectOneFormat", name, w.serial), { [weak self] in
                self?.confirmDisconnectWireless(address: w.serial)
            }))
        }

        guard !items.isEmpty else {
            // 没有在线设备可操作：自动重连已保存设备，失败弹地址输入
            autoReconnectThenPrompt(adb: adb)
            return
        }

        items.append((L.s("wireless.enterAddress"), { [weak self] in
            self?.promptWirelessAddress()
        }))
        let onlineWireless = Set(wirelessDevices.map { $0.serial })
        if savedWirelessDevices.contains(where: { !onlineWireless.contains($0.address) }) {
            items.append((L.s("wireless.reconnectSaved"), { [weak self] in
                self?.autoReconnectThenPrompt(adb: adb)
            }))
        }

        let menu = NSMenu()
        var targets: [MenuActionTarget] = []
        for it in items {
            let target = MenuActionTarget(it.action)
            targets.append(target)
            let item = NSMenuItem(title: it.title,
                                  action: #selector(MenuActionTarget.invoke),
                                  keyEquivalent: "")
            item.target = target
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        _ = targets  // 持有至菜单关闭
    }

    /// USB 流程确认框：展示 IP 与将执行的步骤，确认后执行 tcpip → connect
    private func confirmWirelessFromUSB(adb: String, usbSerial: String, ip: String,
                                        usbModel: String?) {
        let address = "\(ip):5555"
        let alert = NSAlert()
        alert.messageText = L.s("wireless.title")
        alert.informativeText = L.f("wireless.confirmUSBFormat", ip, address)
        alert.addButton(withTitle: L.s("wireless.connect"))
        alert.addButton(withTitle: L.s("action.cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        wirelessBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var errorText: String?
            do {
                try ADB.enableTcpip(adb, serial: usbSerial)
                // adbd 重启 TCP 模式需要一点时间：失败后短暂等待重试 connect
                var connected = false
                var lastError = ""
                for attempt in 0..<5 {
                    if attempt > 0 { Thread.sleep(forTimeInterval: 0.5) }
                    do {
                        try ADB.connectTCP(adb, address: address)
                        if ADB.waitDeviceOnline(adb, serial: address, timeout: 2) {
                            connected = true
                            break
                        }
                    } catch {
                        lastError = error.localizedDescription
                    }
                }
                if !connected {
                    errorText = lastError.isEmpty ? L.s("wireless.errorConnect") : lastError
                }
            } catch {
                errorText = error.localizedDescription
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.wirelessBusy = false
                if let errorText {
                    self.presentAlert(L.s("wireless.failed"), errorText)
                } else {
                    self.activateWireless(address: address,
                                          serial: usbSerial, name: usbModel)
                }
            }
        }
    }

    /// 输入地址直连（无 USB 时，或无线掉线后重连）
    private func promptWirelessAddress() {
        var input = lastWirelessAddress.isEmpty ? (wirelessAddress ?? "") : lastWirelessAddress
        var problem: String?
        while true {
            let alert = NSAlert()
            alert.messageText = L.s("wireless.title")
            alert.informativeText = problem ?? L.s("wireless.inputPrompt")
            alert.addButton(withTitle: L.s("wireless.connect"))
            alert.addButton(withTitle: L.s("action.cancel"))
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
            field.placeholderString = "192.168.1.5:5555"
            field.stringValue = input
            alert.accessoryView = field
            NSApp.activate(ignoringOtherApps: true)
            alert.window.initialFirstResponder = field
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            input = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !input.isEmpty else {
                problem = L.s("wireless.errInvalid")
                continue
            }
            if !input.contains(":") { input += ":5555" }
            let parts = input.split(separator: ":")
            guard parts.count == 2, !parts[0].isEmpty, Int(parts[1]) != nil else {
                problem = L.s("wireless.errInvalid")
                continue
            }
            lastWirelessAddress = input
            connectWirelessDirect(address: input)
            return
        }
    }

    /// 直接 adb connect 指定地址（不经过 tcpip）
    private func connectWirelessDirect(address: String) {
        guard let adb = ADB.findExecutable() else {
            presentAlert(L.s("wireless.failed"), L.s("error.adbMissing"))
            return
        }
        wirelessBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var errorText: String?
            var serial: String?
            var model: String?
            do {
                try ADB.connectTCP(adb, address: address)
                if !ADB.waitDeviceOnline(adb, serial: address, timeout: 3) {
                    errorText = L.s("wireless.errorConnect")
                } else {
                    // 记为「无线连接过的设备」：拿 ro.serialno + 型号供以后认回
                    let ident = ADB.deviceIdentity(adb, address: address)
                    serial = ident?.serial
                    model = ident?.model
                }
            } catch {
                errorText = error.localizedDescription
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.wirelessBusy = false
                if let errorText {
                    self.presentAlert(L.s("wireless.failed"), errorText)
                } else {
                    self.activateWireless(address: address, serial: serial, name: model)
                }
            }
        }
    }

    /// 确认断开当前无线连接
    private func confirmDisconnectWireless(address: String) {
        let alert = NSAlert()
        alert.messageText = L.s("wireless.title")
        alert.informativeText = L.f("wireless.confirmDisconnectFormat", address)
        alert.addButton(withTitle: L.s("wireless.disconnect"))
        alert.addButton(withTitle: L.s("action.cancel"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let adb = ADB.findExecutable() else { return }
        ADB.disconnectTCP(adb, address: address)

        let remaining = ((try? ADB.listDevices(adb)) ?? []).filter { $0.state == "device" }
        let remainingSerials = Set(remaining.map(\.serial))
        let nextWireless = remaining.first { $0.serial.contains(":") }?.serial

        // 当前选择若是刚断开的设备（或已失效）→ 退到剩余在线设备（优先其它无线，其次 USB）
        if let pref = ADB.preferredSerial, remainingSerials.contains(pref) {
            // 保留用户当前选择
        } else if let next = nextWireless ?? remaining.first?.serial {
            ADB.preferredSerial = next
            UserDefaults.standard.set(next, forKey: "SelectedDeviceSerial")
        } else {
            ADB.preferredSerial = nil
            UserDefaults.standard.removeObject(forKey: "SelectedDeviceSerial")
        }

        // 还有其它无线在线 → 无线地址切到它；否则清空
        if let nextWireless {
            wirelessAddress = nextWireless
            UserDefaults.standard.set(nextWireless, forKey: "WirelessAddress")
        } else {
            wirelessAddress = nil
            UserDefaults.standard.removeObject(forKey: "WirelessAddress")
        }

        DeviceCache.shared.invalidate()
        refreshAndroid()
        showToast(L.s("wireless.disconnectedToast"))
    }

    /// 无线连接成功后统一落地：状态、持久化、缓存失效、刷新界面
    private func activateWireless(address: String, serial: String? = nil, name: String? = nil) {
        wirelessAddress = address
        lastWirelessAddress = address
        ADB.preferredSerial = address
        UserDefaults.standard.set(address, forKey: "WirelessAddress")
        UserDefaults.standard.set(address, forKey: "SelectedDeviceSerial")
        if let serial, !serial.isEmpty {
            recordWirelessDevice(serial: serial, address: address, name: name)
        }
        DeviceCache.shared.invalidate()
        refreshAndroid()
        showToast(L.f("wireless.connectedToast", address))
    }
}

// MARK: - 设置：adb 路径

/// 设置窗口：按分区组织，新增选项只需加一个 Section 视图并挂到下方 Form。
struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                GeneralSettingsSection(model: model)
                ADBSettingsSection(model: model)
            }
            .formStyle(.grouped)

            Divider()
            ADBSetupDisclosure(expanded: $model.guideExpanded)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
        // 收起态也需保证上方 Form 完整显示（约 480pt），否则「手動指定」卡片底部被裁
        .frame(width: 620, height: model.guideExpanded ? 730 : 560)
        .focusEffectDisabled()
        // 语言切换后重建，使本窗口内文案重新取值
        .id(model.languageRevision)
        .onAppear { model.refreshADBInfo() }
    }
}

/// 通用分区。后续主题、语言切换等选项加在这里。
struct GeneralSettingsSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Section {
            // 语言：显式列出可选项，切换即时生效
            Picker(selection: $model.language) {
                ForEach(AppLanguage.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            } label: {
                // 地球图标：明示这一行是语言设置
                Label {
                    Text(L.s("settings.language"))
                } icon: {
                    Image(systemName: "globe")
                }
            }
            .pickerStyle(.menu)

            Toggle(isOn: $model.showHiddenFiles) {
                Text(L.s("menu.showHidden"))
            }
            .toggleStyle(.switch)

            // 截图默认保存目录：已设置则截图免弹窗直存；清除后回到每次选位置
            LabeledContent {
                HStack(spacing: 8) {
                    if let dir = model.screenshotSaveDir, !dir.isEmpty {
                        Text((dir as NSString).abbreviatingWithTildeInPath)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(dir)
                        Button(L.s("action.clear")) {
                            model.screenshotSaveDir = nil
                        }
                        .controlSize(.small)
                    } else {
                        Text(L.s("settings.screenshotDirUnset"))
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                    }
                    Button(L.s("action.choose")) {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.canCreateDirectories = true
                        panel.prompt = L.s("action.choose")
                        if panel.runModal() == .OK, let url = panel.url {
                            model.screenshotSaveDir = url.path
                        }
                    }
                    .controlSize(.small)
                }
            } label: {
                Label {
                    Text(L.s("settings.screenshotDir"))
                } icon: {
                    Image(systemName: "camera.viewfinder")
                }
            }
        } header: {
            Text(L.s("settings.general"))
        }
    }
}

/// adb 分区：路径、版本、来源与手动指定
struct ADBSettingsSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
                Section {
                    LabeledContent(L.s("settings.currentPath")) {
                        if let path = model.adbPath {
                            Text(path)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .multilineTextAlignment(.trailing)
                                .lineLimit(3)
                                .truncationMode(.middle)
                                .frame(maxWidth: 400, alignment: .trailing)
                        } else {
                            Text(L.s("settings.notFound")).foregroundStyle(.orange)
                        }
                    }
                    LabeledContent(L.s("settings.version")) {
                        if let v = model.adbVersion {
                            Text(v).textSelection(.enabled)
                        } else if model.adbPath != nil {
                            Text(L.s("status.loading")).foregroundStyle(.secondary)
                        } else {
                            Text("—").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent(L.s("settings.source")) {
                        Text(model.adbPath == nil
                             ? "—"
                             : (model.adbIsManual ? L.s("settings.manualSection") : L.s("settings.auto")))
                            .foregroundStyle(.secondary)
                    }
                    if let problem = model.adbProblem {
                        Text(L.f(problem.key, problem.path))
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .textSelection(.enabled)
                    }
                } header: {
                    Text("adb")
                }

                Section {
                    HStack(spacing: 8) {
                        TextField(L.s("settings.pathPlaceholder"), text: $model.adbPathInput)
                            .font(.system(.body, design: .monospaced))
                            .onSubmit { model.applyManualADBPath(model.adbPathInput) }
                        Button(L.s("action.choose")) { model.chooseADBExecutable() }
                    }
                    HStack(spacing: 8) {
                        Button(L.s("action.apply")) { model.applyManualADBPath(model.adbPathInput) }
                            .disabled(model.adbValidating
                                      || model.adbPathInput.trimmingCharacters(in: .whitespaces).isEmpty)
                        Button(L.s("settings.auto")) { model.resetADBPathToAuto() }
                            .disabled(!model.adbIsManual && model.adbPathInput.isEmpty)
                        Button(L.s("settings.redetect")) {
                            model.refreshADBInfo()
                            model.refreshAndroid()
                        }
                        if model.adbValidating {
                            ProgressView().controlSize(.mini)
                        }
                        Spacer()
                    }
                    if let msg = model.adbValidationMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(model.adbValidationOK ? Color.green : Color.orange)
                            .textSelection(.enabled)
                    }
                } header: {
                    Text(L.s("settings.manualSection"))
                }
        }
    }
}

/// 安装与配置引导：下载官方包 / Homebrew / PATH 配置
/// 安装引导（可折叠）。安装 adb 是低频、非必需操作，默认收起为一行 Disclosure；
/// adb 缺失/路径失效时由调用方传入 expanded 绑定自动展开。
struct ADBSetupDisclosure: View {
    @Binding var expanded: Bool
    var compact = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            // 显式左对齐并撑满宽度：DisclosureGroup 默认会把内容居中
            ADBSetupGuideView(compact: true)
                .padding(.top, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            // 只用三角表达展开/收起，不再叠加下载图标（语义重复）
            Text(L.s("guide.title"))
                .font(compact ? .caption : .body)
        }
        .focusable(false)
    }
}

struct ADBSetupGuideView: View {
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            guideRow(
                index: "1",
                title: L.s("guide.step1"),
                detail: L.s("guide.step1Detail")
            ) {
                HStack(spacing: 8) {
                    Button(L.s("guide.downloadMac")) { NSWorkspace.shared.open(ADB.macZipURL) }
                        .controlSize(.small)
                    Button(L.s("guide.downloadPage")) { NSWorkspace.shared.open(ADB.downloadURL) }
                        .controlSize(.small)
                }
            }

            guideRow(
                index: "2",
                title: L.s("guide.step2"),
                detail: nil
            ) {
                commandRow(ADB.brewCommand)
            }

            guideRow(
                index: "3",
                title: L.s("guide.step3"),
                detail: L.s("guide.step3Detail")
            ) {
                commandRow(ADB.pathExportCommand)
            }
        }
    }

    @ViewBuilder
    private func guideRow<Actions: View>(
        index: String, title: String, detail: String?,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(index + ".")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .frame(width: 14, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption)
                if let detail {
                    Text(detail).font(.caption2).foregroundStyle(.secondary)
                }
                actions()
            }
        }
    }

    private func commandRow(_ command: String) -> some View {
        HStack(spacing: 6) {
            Text(command)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.06)))
            Button(L.s("action.copy")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
            }
            .controlSize(.small)
        }
    }
}

// MARK: - 主界面

struct ContentView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HSplitView {
                macPane
                androidPane
            }
            .frame(minHeight: 320)
            TransferPanelView(transfers: model.transfers)
            Divider()
            statusBar
        }
        // 不显示键盘焦点环：避免启动或列表重建后某个按钮被自动圈亮。
        // 仅作用于主窗口内容，弹窗（NSOpenPanel / NSAlert）的输入焦点不受影响。
        .focusEffectDisabled()
        .frame(minWidth: 860, minHeight: 560)
        // 内嵌 toast：截图保存成功等轻反馈，3s 自动消失，不打断操作
        .overlay(alignment: .bottom) {
            if let toast = model.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(toast)
                        .font(.callout)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    Capsule().fill(.regularMaterial)
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 2)
                )
                .padding(.bottom, 44)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "candybarphone")
                .font(.system(size: 30))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text("MacDroid")
                    .font(.title2.bold())
                Text(L.s("app.subtitle"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            // 有线（USB）连接胶囊：图标按状态着色（绿=已连接 / 橙=未授权 / 灰=未连接）；
            // 已连接时显示设备名，未连接/未授权显示「USB」
            HStack(spacing: 5) {
                Image(systemName: "cable.connector")
                    .font(.callout)
                    .foregroundStyle(model.usbConnected ? Color.green
                                     : (model.usbUnauthorized ? Color.orange : Color.secondary))
                Text(model.usbConnected ? (model.usbDeviceName ?? L.s("conn.usb")) : L.s("conn.usb"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.quaternary, in: Capsule())
            .help(model.usbConnected ? L.s("conn.usbOn")
                  : (model.usbUnauthorized ? L.s("device.unauthorized") : L.s("conn.usbOff")))

            // 无线连接（adb tcpip 5555）胶囊：图标按状态着色；点击连接/断开
            Button { model.wirelessButtonTapped() } label: {
                HStack(spacing: 5) {
                    if model.wirelessBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "wifi")
                            .font(.callout)
                            .foregroundStyle(model.wirelessConnected ? Color.green : Color.secondary)
                    }
                    Text(model.wirelessPillText)
                        .font(.callout)
                        .foregroundStyle(model.wirelessConnected ? .primary : .secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.quaternary, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .disabled(model.wirelessBusy)
            .help(L.s("wireless.tooltip"))

            // 显式设置入口：图标 + 文字按钮（adb 胶囊仍可点击，作为快捷方式保留）
            LabelButton(symbol: "gearshape", title: L.s("settings.title"),
                        action: { SettingsWindow.show(model: model) })
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            // 设备连接状态圆点：绿=已连接（USB 或无线），灰=未连接
            Circle()
                .fill(model.usbConnected || model.wirelessConnected ? Color.green : Color.secondary)
                .frame(width: 7, height: 7)
                .help(model.usbConnected || model.wirelessConnected
                      ? L.s("status.connected") : L.s("status.disconnected"))
            if model.macLoading || model.androidLoading {
                ProgressView()
                    .controlSize(.mini)
                Text(L.s("status.loading"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if model.transfers.activeCount > 0 {
                ProgressView()
                    .controlSize(.mini)
                Text(L.f("transfer.runningCountFormat", model.transfers.activeCount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(L.s("status.ready"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // adb 状态：点击打开 adb 路径设置（从头部移来）
            Button { SettingsWindow.show(model: model) } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(model.adbPillColor)
                        .frame(width: 6, height: 6)
                    Text(model.adbPillText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help(L.s("adb.settings"))
            Spacer()
            Text("v\(appVersion)")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    /// `finder` 符号仅较新系统提供；旧系统回退到通用图标，避免显示空白
    private static let finderSymbol: String = {
        NSImage(systemSymbolName: "finder", accessibilityDescription: nil) != nil
            ? "finder" : "macwindow"
    }()

    private var macPane: some View {
        FilePaneView(
            title: "Mac",
            subtitle: model.macPath,
            symbol: "desktopcomputer",
            path: model.macPath,
            rootLabel: L.s("breadcrumb.macRoot"),
            rootSymbol: "house",
            rootTarget: FileManager.default.homeDirectoryForCurrentUser.path,
            onNavigate: { model.navigateMac(to: $0) },
            entries: model.macEntries,
            selection: $model.macSelection,
            isLoading: model.macLoading,
            error: model.macError,
            emptyTitle: L.s("pane.emptyDir"),
            emptySubtitle: "",
            canGoUp: parentPath(model.macPath) != nil,
            onRefresh: { model.refreshMac() },
            onGoUp: { model.macGoUp() },
            onOpen: { model.enterMacDirectory($0) },
            onChooseFolder: { model.chooseMacFolder() },
            onSelect: { model.selectMac($0) },
            storage: model.macStorage,
            macInfo: model.macInfo,
            hiddenFilesToggle: (isOn: model.showHiddenFiles,
                                perform: { model.toggleHiddenFiles() }),
            paneID: "mac",
            showsSetupGuide: false,
            actions: [
                PaneAction(
                    title: L.s("action.upload"), symbol: "arrow.up.doc",
                    isEnabled: !model.macSelection.isEmpty && model.deviceStatus.isConnected,
                    perform: { model.uploadSelection() }),
                PaneAction(
                    title: L.s("action.newFolder"), symbol: "folder.badge.plus",
                    isEnabled: true,
                    perform: { model.createMacFolder() }),
                PaneAction(
                    title: L.s("action.delete"), symbol: "trash",
                    isEnabled: !model.macSelection.isEmpty,
                    perform: { model.deleteMacSelection() }),
                PaneAction(
                    title: L.s("action.showInFinder"), symbol: Self.finderSymbol,
                    isEnabled: true,
                    perform: { model.showMacInFinder() })
            ],
            fileSizeSortAscending: model.macSizeSortAscending,
            onToggleSizeSort: { model.toggleMacSizeSort() },
            quickDirs: model.macQuickDirs
        )
    }

    private var androidPane: some View {
        FilePaneView(
            title: "Android",
            subtitle: model.deviceStatus.isConnected
                ? model.androidPath.replacingOccurrences(of: "/$", with: "", options: .regularExpression)
                : "",
            symbol: "candybarphone",
            path: model.androidPath,
            rootLabel: L.s("breadcrumb.androidRoot"),
            rootSymbol: "internaldrive",
            rootTarget: "/sdcard",
            onNavigate: { model.navigateAndroid(to: $0) },
            entries: model.androidEntries,
            selection: $model.androidSelection,
            isLoading: model.androidLoading,
            error: model.androidError,
            emptyTitle: model.deviceStatus.isConnected ? L.s("pane.emptyDir") : L.s("device.disconnected"),
            emptySubtitle: model.deviceStatus.isConnected
                ? ""
                : L.s("pane.connectHint"),
            canGoUp: model.deviceStatus.isConnected && parentPath(model.androidPath) != nil,
            onRefresh: { model.refreshAndroid() },
            onGoUp: { model.androidGoUp() },
            onOpen: { model.enterAndroidDirectory($0) },
            onChooseFolder: nil,
            onSelect: { model.selectAndroid($0) },
            storage: model.androidStorage,
            deviceInfo: model.androidInfo,
            hiddenFilesToggle: (isOn: model.showHiddenFiles,
                                perform: { model.toggleHiddenFiles() }),
            paneID: "android",
            showsSetupGuide: model.deviceStatus.needsSetupGuide,
            guideExpanded: $model.guideExpanded,
            onOpenSettings: { SettingsWindow.show(model: model) },
            onScreenshot: { model.takeAndroidScreenshot() },
            screenshotBusy: model.screenshotBusy,
            actions: model.androidPaneMode == .files ? [
                PaneAction(
                    title: L.s("action.download"), symbol: "arrow.down.doc",
                    isEnabled: !model.androidSelection.isEmpty && model.deviceStatus.isConnected,
                    perform: { model.downloadSelection() }),
                PaneAction(
                    title: L.s("action.rename"), symbol: "pencil",
                    isEnabled: model.androidSelection.count == 1 && model.deviceStatus.isConnected,
                    perform: { model.renameAndroidSelection() }),
                PaneAction(
                    title: L.s("action.newFolder"), symbol: "folder.badge.plus",
                    isEnabled: model.deviceStatus.isConnected,
                    perform: { model.createAndroidFolder() }),
                PaneAction(
                    title: L.s("action.delete"), symbol: "trash",
                    isEnabled: !model.androidSelection.isEmpty && model.deviceStatus.isConnected,
                    perform: { model.deleteAndroidSelection() })
            ] : [
                // 应用视图也保留一条动作按钮：显示所选应用的 APK 详情，
                // 使底部操作行与 Mac 侧（文件视图 3 按钮）高度一致。
                PaneAction(
                    title: L.s("apps.details"), symbol: "info.circle",
                    isEnabled: model.deviceStatus.isConnected
                        && model.androidSelection.count == 1,
                    perform: { model.showAppDetails() }),
                PaneAction(
                    title: L.s("apps.copyPackage"), symbol: "doc.on.doc",
                    isEnabled: model.canCopySelectedAppPackage,
                    perform: { model.copySelectedAppPackageName() })
            ],
            paneMode: (
                current: model.androidPaneMode,
                switchTo: { model.switchAndroidPaneMode($0) }),
            deviceSwitcher: (devices: model.onlineDevices,
                             activeSerial: model.activeDeviceSerial,
                             onSelect: { model.selectAndroidDevice($0) }),
            appsSearch: $model.appsSearchText,
            appsIsLoading: model.androidAppsLoading,
            apps: model.androidApps,
            busyApps: model.busyAppPackages,
            onUninstallApp: { model.uninstallApp($0) },
            onExportApp: { model.exportAppApk($0) },
            onRefreshApps: { model.refreshAndroidApps() },
            appSort: (field: model.appSortField, ascending: model.appSortAscending),
            onSortApps: { model.toggleAppSort($0) },
            fileSizeSortAscending: model.androidSizeSortAscending,
            onToggleSizeSort: { model.toggleAndroidSizeSort() },
            quickDirs: model.androidQuickDirs,
            userOnlyToggle: (
                isOn: model.showUserAppsOnly,
                perform: { model.showUserAppsOnly.toggle() }),
            appsShowUserOnly: model.showUserAppsOnly
        )
    }
}

// MARK: - 文件面板

// MARK: - 图标按钮（常态淡底 / hover 加深 / 按下更深）

/// CLT 工具链无 @State 宏，hover / 复制反馈等行内瞬时状态放 ObservableObject
/// NSMenuItem 的闭包 target（NSMenuItem.target 为弱引用，弹出期间需外部持有）
final class MenuActionTarget: NSObject {
    let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    @objc func invoke() { handler() }
}

final class HoverState: ObservableObject {
    @Published var hovering = false
    /// 包名复制成功后的短暂反馈（行内各自独立）
    @Published var copied = false
}

struct IconButtonStyle: ButtonStyle {
    let hovering: Bool
    var isActive = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(
                !isEnabled ? Color.secondary.opacity(0.4)
                    : (isActive ? Color.accentColor : Color.secondary))
            .frame(width: 22, height: 20)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(isActive && isEnabled
                          ? Color.accentColor.opacity(configuration.isPressed ? 0.28 : (hovering ? 0.22 : 0.15))
                          : Color.primary.opacity(
                              !isEnabled ? 0.03 : (configuration.isPressed ? 0.16 : (hovering ? 0.10 : 0.05))))
            )
            .contentShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    var isDisabled = false
    var isActive = false
    let action: () -> Void
    @ObservedObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(IconButtonStyle(hovering: hover.hovering, isActive: isActive))
        .disabled(isDisabled)
        .focusable(false)
        .help(help)
        .onHover { hover.hovering = $0 }
    }
}

// MARK: - 常用目录按钮（NSButton + NSMenu 自绘）

/// SwiftUI Menu 的样式会接管 label（吞自绘箭头、覆盖颜色），
/// 这里用 NSViewRepresentable 包 NSButton：星形 + chevron 图标自绘，
/// 点击在按钮下方弹出 NSMenu。颜色对齐 IconButtonStyle 的 secondary，
/// 再降一档透明度，视觉重量低于邻座导航图标。
struct QuickDirsButton: NSViewRepresentable {
    let dirs: [QuickDir]
    let onNavigate: (String) -> Void

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton()
        button.isBordered = false
        button.title = ""
        button.wantsLayer = true
        button.layer?.cornerRadius = 5
        button.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
        button.target = context.coordinator
        button.action = #selector(Coordinator.showMenu(_:))
        button.setButtonType(.momentaryChange)
        button.focusRingType = .none
        applyImage(to: button)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.dirs = dirs
        context.coordinator.onNavigate = onNavigate
        applyImage(to: button)
    }

    /// 星形(11pt) + chevron(7pt) 合成一张模板图，由 contentTintColor 统一着色。
    /// 注意不能用 sourceAtop 手工混色：secondaryLabelColor 本身是黑+透明度，
    /// 混到不透明底图上会把半透明灰烤成纯黑（实测 alpha=1 的黑色）。
    /// 模板图 + contentTintColor 由 AppKit 正确应用透明度，且自动适配明暗模式。
    private func applyImage(to button: NSButton) {
        let starCfg = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        let chevCfg = NSImage.SymbolConfiguration(pointSize: 7, weight: .semibold)
        let star = NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(starCfg)
        let chev = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(chevCfg)
        let starSize = star?.size ?? NSSize(width: 12, height: 12)
        let chevSize = chev?.size ?? NSSize(width: 7, height: 5)
        let gap: CGFloat = 2
        let total = NSSize(width: starSize.width + gap + chevSize.width,
                           height: max(starSize.height, chevSize.height))
        let img = NSImage(size: total, flipped: false) { _ in
            star?.draw(in: NSRect(x: 0, y: (total.height - starSize.height) / 2,
                                  width: starSize.width, height: starSize.height))
            chev?.draw(in: NSRect(x: starSize.width + gap,
                                  y: (total.height - chevSize.height) / 2,
                                  width: chevSize.width, height: chevSize.height))
            return true
        }
        img.isTemplate = true
        button.image = img
        button.imagePosition = .imageOnly
        button.contentTintColor = NSColor.secondaryLabelColor.withAlphaComponent(0.75)
    }

    func makeCoordinator() -> Coordinator { Coordinator(dirs: dirs, onNavigate: onNavigate) }

    final class Coordinator: NSObject {
        var dirs: [QuickDir]
        var onNavigate: (String) -> Void
        private var chosen: QuickDir?

        init(dirs: [QuickDir], onNavigate: @escaping (String) -> Void) {
            self.dirs = dirs
            self.onNavigate = onNavigate
        }

        @objc func showMenu(_ sender: NSButton) {
            let menu = NSMenu()
            for dir in dirs {
                let item = NSMenuItem(title: L.s(dir.nameKey),
                                      action: #selector(pick(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = dir.path
                item.image = NSImage(systemSymbolName: dir.symbol, accessibilityDescription: nil)
                menu.addItem(item)
            }
            // 在按钮正下方弹出（NSMenu 坐标：视图左下原点向下偏移）
            menu.popUp(positioning: nil,
                       at: NSPoint(x: 0, y: sender.bounds.height + 4),
                       in: sender)
        }

        @objc private func pick(_ item: NSMenuItem) {
            guard let path = item.representedObject as? String else { return }
            onNavigate(path)
        }
    }
}

/// Android 栏标题旁的设备切换菜单（USB / 无线同时在线时显示）。
/// NSButton + NSMenu 自绘：按钮显示当前设备名 + 小箭头，点击弹出在线设备列表。
struct DeviceSwitcherButton: NSViewRepresentable {
    let devices: [ConnectedDevice]
    let activeSerial: String?
    let onSelect: (String) -> Void

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton()
        button.isBordered = false
        button.title = ""
        button.target = context.coordinator
        button.action = #selector(Coordinator.showMenu(_:))
        button.setButtonType(.momentaryChange)
        button.focusRingType = .none
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.devices = devices
        context.coordinator.activeSerial = activeSerial
        context.coordinator.onSelect = onSelect
        let active = devices.first { $0.serial == activeSerial }
        let name = active?.displayName ?? L.s("device.switchTitle")
        let title = NSAttributedString(
            string: name + " ",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
        button.attributedTitle = title
        button.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .semibold))
        button.imagePosition = .imageTrailing
        button.sizeToFit()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(devices: devices, activeSerial: activeSerial, onSelect: onSelect)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSButton,
                      context: Context) -> CGSize? {
        nsView.fittingSize
    }

    final class Coordinator: NSObject {
        var devices: [ConnectedDevice]
        var activeSerial: String?
        var onSelect: (String) -> Void

        init(devices: [ConnectedDevice], activeSerial: String?,
             onSelect: @escaping (String) -> Void) {
            self.devices = devices
            self.activeSerial = activeSerial
            self.onSelect = onSelect
        }

        @objc func showMenu(_ sender: NSButton) {
            let menu = NSMenu()
            for dev in devices {
                let kind = dev.isWireless ? L.s("device.kindWireless") : "USB"
                let item = NSMenuItem(title: "\(dev.displayName) · \(kind)",
                                      action: #selector(pick(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = dev.serial
                item.state = dev.serial == activeSerial ? .on : .off
                menu.addItem(item)
            }
            menu.popUp(positioning: nil,
                       at: NSPoint(x: 0, y: sender.bounds.height + 4),
                       in: sender)
        }

        @objc private func pick(_ item: NSMenuItem) {
            guard let serial = item.representedObject as? String else { return }
            onSelect(serial)
        }
    }
}

// MARK: - 路径面包屑

/// 路径的一段：显示名 + 点击后跳转的累计绝对路径
struct PathCrumb: Identifiable {
    let id: String
    let name: String
    let target: String
    let isRoot: Bool
}

/// 把绝对路径拆成可点击的段。
/// - rootTarget 之前的前缀被收敛进首段（Mac 传 home，于是 /Users/xxx 直接显示为「个人目录」，
///   与 Finder / 参考实现一致；设备传 "/" 则逐段展开）。
/// - 首段用 rootLabel + 图标；其余段为真实目录名。
func pathCrumbs(_ path: String, rootLabel: String, rootTarget: String) -> [PathCrumb] {
    let root = rootTarget.hasSuffix("/") && rootTarget.count > 1
        ? String(rootTarget.dropLast()) : rootTarget
    // 路径不在 root 之下（如 Mac 侧浏览 /Users/other 或 /）：
    // 从文件系统根逐段展开，首段用 "/" 而非谎称 Home
    let underRoot = root == "/" || path == root || path.hasPrefix(root + "/")
    let base = underRoot ? root : ""
    let baseName = underRoot ? rootLabel : "/"
    var crumbs: [PathCrumb] = [
        PathCrumb(id: base.isEmpty ? "/" : base, name: baseName,
                  target: base.isEmpty ? "/" : base, isRoot: true)
    ]
    guard path.count > base.count, path.hasPrefix(base) else { return crumbs }
    let rest = String(path.dropFirst(base.count))
    // base 为 "" 或 "/" 时不能再补斜杠，否则拼出 //system
    var acc = base == "/" ? "" : base
    for part in rest.split(separator: "/").map(String.init) {
        acc += "/" + part
        crumbs.append(PathCrumb(id: acc, name: part, target: acc, isRoot: false))
    }
    return crumbs
}

/// 可点击路径面包屑：每段可跳转，末段为当前位置（加重、不可点）。
/// 段过多时中间折叠为「…」菜单，保证首段与当前位置始终可见。
struct BreadcrumbView: View {
    let path: String
    let rootLabel: String
    let rootSymbol: String
    /// 首段代表的绝对路径（Mac=home，设备="/"）
    let rootTarget: String
    let onNavigate: (String) -> Void
    /// 超过该段数就折叠中间部分
    var maxVisible = 4

    var body: some View {
        let crumbs = pathCrumbs(path, rootLabel: rootLabel, rootTarget: rootTarget)
        HStack(spacing: 2) {
            if crumbs.count <= maxVisible {
                ForEach(Array(crumbs.enumerated()), id: \.element.id) { idx, crumb in
                    if idx > 0 { separator }
                    crumbView(crumb, isLast: idx == crumbs.count - 1)
                }
            } else {
                // 首段 + … + 末两段
                crumbView(crumbs[0], isLast: false)
                separator
                Menu {
                    ForEach(crumbs[1..<(crumbs.count - 2)]) { crumb in
                        Button(crumb.name) { onNavigate(crumb.target) }
                    }
                } label: {
                    Text("…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .contentShape(Capsule())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L.s("breadcrumb.more"))
                separator
                ForEach(Array(crumbs.suffix(2).enumerated()), id: \.element.id) { idx, crumb in
                    if idx > 0 { separator }
                    crumbView(crumb, isLast: idx == 1)
                }
            }
        }
        .lineLimit(1)
    }

    private var separator: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(.tertiary)
    }

    @ViewBuilder
    private func crumbView(_ crumb: PathCrumb, isLast: Bool) -> some View {
        if isLast {
            // 当前位置：加重显示，不可点
            HStack(spacing: 3) {
                if crumb.isRoot { Image(systemName: rootSymbol).font(.caption2) }
                Text(crumb.name)
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .help(crumb.target)
        } else {
            CrumbButton(crumb: crumb, rootSymbol: rootSymbol, onNavigate: onNavigate)
        }
    }
}

/// 单个可点击面包屑段（hover 胶囊底，与参考实现一致）
struct CrumbButton: View {
    let crumb: PathCrumb
    let rootSymbol: String
    let onNavigate: (String) -> Void
    @ObservedObject private var hover = HoverState()

    var body: some View {
        Button { onNavigate(crumb.target) } label: {
            HStack(spacing: 3) {
                if crumb.isRoot { Image(systemName: rootSymbol).font(.caption2) }
                Text(crumb.name)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.primary.opacity(hover.hovering ? 0.10 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(crumb.target)
        .onHover { hover.hovering = $0 }
    }
}

/// 图标 + 文字按钮：用于需要被明确识别的入口（如“设置”），
/// 比纯图标按钮更醒目，带 hover / 按下反馈。
struct LabelButtonStyle: ButtonStyle {
    let hovering: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.4))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            // 常态与状态胶囊同底（.quaternary），hover / 按下再叠加加深，
            // 确保它看起来是个可点按钮而不是装饰性文字
            .background {
                ZStack {
                    Capsule().fill(.quaternary)
                    if isEnabled && (hovering || configuration.isPressed) {
                        Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.08))
                    }
                }
            }
            .contentShape(Capsule())
    }
}

struct LabelButton: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @ObservedObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title)
            }
        }
        .buttonStyle(LabelButtonStyle(hovering: hover.hovering))
        .focusable(false)
        .help(title)
        .onHover { hover.hovering = $0 }
    }
}

// MARK: - 存储容量 / 设备信息条

/// 容量条：细进度条 + 「已用 / 总量 · 可用」文字。
/// 空间紧张（≥90%）时进度条转橙，提示用户注意。
struct StorageBarView: View {
    let storage: StorageInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    Capsule()
                        .fill(storage.usedFraction >= 0.9 ? Color.orange : Color.accentColor)
                        .frame(width: max(2, geo.size.width * storage.usedFraction))
                }
            }
            .frame(height: 4)

            HStack(spacing: 4) {
                Text(L.f("storage.usedFormat",
                         storageSizeText(storage.used), storageSizeText(storage.total)))
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(L.f("storage.freeFormat", storageSizeText(storage.available)))
                Spacer(minLength: 0)
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
        }
        .help(storage.label ?? "")
    }
}

/// Android 设备概况：单行 chip，字段顺序与 Mac 栏一致
/// （设备名 / 系统版本 / 内存 / 开机时间）
struct DeviceInfoBarView: View {
    let info: AndroidDeviceInfo

    var body: some View {
        HStack(spacing: 6) {
            if let name = info.nameText {
                chip("candybarphone", name)
            }
            // 第二项：处理器型号，对应 Mac 的芯片
            if let proc = info.processor {
                chip("cpu", proc)
            }
            if let sys = info.systemText {
                chip("gearshape", sys)
            }
            if let mem = info.memoryText {
                chip("memorychip", mem)
            }
            if let uptime = info.uptimeText {
                chip("clock", uptime)
            }
            Spacer(minLength: 0)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func chip(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(text)
        }
        .fixedSize()
    }
}

/// Mac 主机概况：单行 chip，字段顺序与 Android 栏一致
/// （芯片 / macOS 版本 / 内存 / 开机时间）
struct MacInfoBarView: View {
    let info: MacDeviceInfo

    var body: some View {
        HStack(spacing: 6) {
            // 第一项：机器型号名（如 "Mac mini"），对应 Android 的手机型号
            if let model = info.marketingModel {
                chip("desktopcomputer", model)
            }
            if let cpu = info.cpuText {
                chip("cpu", cpu)
            }
            if let os = info.osText {
                chip("gearshape", os)
            }
            if let mem = info.memoryText {
                chip("memorychip", mem)
            }
            if let uptime = info.uptimeText {
                chip("clock", uptime)
            }
            Spacer(minLength: 0)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func chip(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(text)
        }
        .fixedSize()
    }
}

struct PaneAction {
    let title: String
    let symbol: String
    var isEnabled: Bool = false
    var perform: () -> Void = {}
}

/// 常用目录快捷入口：图标 + 本地化键 + 绝对路径。
/// 候选先按存在性过滤再进菜单，避免点了报错。
struct QuickDir: Identifiable {
    let symbol: String
    let nameKey: String
    let path: String
    var id: String { path }
}

/// 曾通过无线（adb tcpip）连接过的设备记录。
/// serial 是设备硬件序列号（ro.serialno，与 USB serial 一致）——IP 变化后
/// 扫描网段时靠它确认「找到的还是同一台设备」；address 为上次已知的 ip:5555。
struct WirelessDevice: Codable, Equatable {
    var serial: String
    var address: String
    var name: String?
}

/// 当前在线的设备（USB 或无线 ip:port），供 Android 栏设备切换菜单用。
struct ConnectedDevice: Identifiable, Equatable {
    let serial: String
    let model: String?
    var id: String { serial }
    /// 网络 serial 形如 ip:port，代表无线连接
    var isWireless: Bool { serial.contains(":") }
    var displayName: String {
        model?.replacingOccurrences(of: "_", with: " ") ?? serial
    }
}

struct FilePaneView: View {
    let title: String
    let subtitle: String
    let symbol: String
    /// 完整绝对路径（面包屑据此拆段）
    let path: String
    /// 面包屑首段：显示名与 SF Symbol（Mac=个人目录，Android=内部存储）
    let rootLabel: String
    let rootSymbol: String
    /// 首段代表的绝对路径（Mac=home，设备="/"）
    let rootTarget: String
    /// 点击面包屑某段：跳转到该段的累计绝对路径
    let onNavigate: (String) -> Void
    let entries: [FileEntry]
    @Binding var selection: Set<String>
    let isLoading: Bool
    let error: ADBError?
    let emptyTitle: String
    let emptySubtitle: String
    let canGoUp: Bool
    let onRefresh: () -> Void
    let onGoUp: () -> Void
    let onOpen: (FileEntry) -> Void
    let onChooseFolder: (() -> Void)?
    let onSelect: (FileEntry) -> Void
    /// 存储容量（nil 时不显示容量条）
    var storage: StorageInfo? = nil
    /// 设备概况（仅 Android 栏传入）
    var deviceInfo: AndroidDeviceInfo? = nil
    /// Mac 主机概况（仅 Mac 栏传入，用于底部信息行对齐）
    var macInfo: MacDeviceInfo? = nil
    /// 仅 Mac 栏提供：隐藏文件开关（nil 时不显示）
    var hiddenFilesToggle: (isOn: Bool, perform: () -> Void)? = nil
    /// 行点击监视器的 ID 前缀，避免两栏同名条目互相覆盖
    var paneID = "pane"
    /// adb 缺失/路径无效时，在错误态展示安装引导与设置入口
    var showsSetupGuide = false
    /// 安装引导展开状态（仅 Android 栏传入）
    var guideExpanded: Binding<Bool>? = nil
    var onOpenSettings: (() -> Void)? = nil
    /// 仅 Android 栏提供：截图按钮（nil 时不显示）；busy 时按钮转进度圈
    var onScreenshot: (() -> Void)? = nil
    var screenshotBusy = false
    let actions: [PaneAction]
    /// 仅 Android 栏提供：文件/应用视图切换（nil 时不显示切换器）
    var paneMode: (current: AndroidPaneMode, switchTo: (AndroidPaneMode) -> Void)? = nil
    /// 仅 Android 栏提供：设备切换菜单（多设备在线时显示在标题旁）
    var deviceSwitcher: (devices: [ConnectedDevice],
                         activeSerial: String?,
                         onSelect: (String) -> Void)? = nil
    /// 仅应用视图：搜索框文本（父视图持有）
    var appsSearch: Binding<String> = .constant("")
    /// 仅应用视图：应用列表加载中
    var appsIsLoading: Bool = false
    /// 仅应用视图：应用列表数据
    var apps: [AndroidApp] = []
    /// 仅应用视图：正在卸载/启动的包名集合（行内转圈）
    var busyApps: Set<String> = []
    /// 仅应用视图：卸载应用
    var onUninstallApp: ((AndroidApp) -> Void)? = nil
    /// 仅应用视图：导出 APK
    var onExportApp: ((AndroidApp) -> Void)? = nil
    /// 仅应用视图：刷新应用列表（nil 时回退到 onRefresh）
    var onRefreshApps: (() -> Void)? = nil
    /// 仅应用视图：当前排序字段与升降序（nil 时不排序，表头不可点）
    var appSort: (field: AppSortField, ascending: Bool)? = nil
    /// 仅应用视图：点击表头切换排序
    var onSortApps: ((AppSortField) -> Void)? = nil
    /// 文件视图：Size 排序状态（nil = 默认顺序）与点击回调
    var fileSizeSortAscending: Bool? = nil
    var onToggleSizeSort: (() -> Void)? = nil
    /// 文件视图：常用目录快捷菜单（空数组时不显示按钮）
    var quickDirs: [QuickDir] = []
    /// 仅应用视图：仅显示第三方应用开关（isOn + perform）
    var userOnlyToggle: (isOn: Bool, perform: () -> Void)? = nil
    /// 仅应用视图：仅第三方过滤开关状态（读取用）
    var appsShowUserOnly: Bool = false

    /// 应用视图表头可排序单元格：点击切换升降序，并显示当前排序箭头
    private func sortableHeader(_ title: String, field: AppSortField,
                                width: CGFloat) -> some View {
        Button {
            onSortApps?(field)
        } label: {
            HStack(spacing: 3) {
                Text(title)
                if let appSort, appSort.field == field {
                    Image(systemName: appSort.ascending ? "arrow.up" : "arrow.down")
                        .font(.system(size: 8, weight: .bold))
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .frame(width: width, alignment: .leading)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.headline)
                // 多设备在线（USB + 无线）：标题旁显示当前设备名的切换菜单
                if let switcher = deviceSwitcher, switcher.devices.count > 1 {
                    DeviceSwitcherButton(devices: switcher.devices,
                                         activeSerial: switcher.activeSerial,
                                         onSelect: switcher.onSelect)
                }
                Spacer()
                // 当前真实路径：标题右侧常驻显示（caption2 淡灰等宽感）。
                // 中段截断保住尾部目录名；hover 提示完整路径；双击复制。
                // 应用视图无目录概念，不显示。
                if !subtitle.isEmpty, paneMode?.current != .apps {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(subtitle)
                        .textSelection(.enabled)
                        .frame(maxWidth: 300, alignment: .trailing)
                        .padding(.trailing, paneMode != nil ? 8 : 0)
                }
                // 文件/应用视图切换（仅 Android 栏传入时显示）
                if let paneMode {
                    PaneSegmentedControl(
                        current: paneMode.current,
                        onChange: paneMode.switchTo)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            // 标题行统一固定高度：左右两栏（Mac 无分段控件）行高一致，
            // 保证下方表头与文件行水平对齐。
            .frame(minHeight: 42)

            // 应用视图：不显示面包屑/路径工具栏（无目录概念），只留刷新
            if paneMode?.current != .apps {
                HStack(spacing: 6) {
                    IconButton(symbol: "arrow.up", help: L.s("tooltip.goUp"),
                               isDisabled: !canGoUp || isLoading, action: onGoUp)

                    // 快速返回根目录（Mac=用户目录 ~，Android=SD 卡 /sdcard）
                    IconButton(symbol: rootSymbol,
                               help: L.s("tooltip.goRoot"),
                               isDisabled: path == rootTarget,
                               action: { onNavigate(rootTarget) })

                    // 常用目录：下拉菜单直达（下载/文档/iCloud/相册等，已按存在性过滤）。
                    // SwiftUI Menu 的 borderlessButton 样式会接管 label 渲染
                    // （吞掉自绘 chevron、覆盖颜色），改用 NSButton+NSMenu 自绘，
                    // 尺寸/颜色/箭头完全可控。
                    if !quickDirs.isEmpty {
                        QuickDirsButton(dirs: quickDirs, onNavigate: onNavigate)
                            .frame(width: 34, height: 20)
                            .help(L.s("tooltip.quickDirs"))
                    }

                    BreadcrumbView(path: path, rootLabel: rootLabel,
                                   rootSymbol: rootSymbol, rootTarget: rootTarget,
                                   onNavigate: onNavigate)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let onChooseFolder {
                        IconButton(symbol: "folder.badge.gear", help: L.s("tooltip.chooseFolder"),
                                   action: onChooseFolder)
                    }
                    // 切换隐藏文件（两栏共用 showHiddenFiles 开关）
                    if let toggle = hiddenFilesToggle {
                        IconButton(symbol: toggle.isOn ? "eye" : "eye.slash",
                                   help: toggle.isOn ? L.s("tooltip.hideHidden") : L.s("tooltip.showHidden"),
                                   isActive: toggle.isOn,
                                   action: toggle.perform)
                    }
                    IconButton(symbol: "arrow.clockwise", help: L.s("tooltip.refresh"),
                               isDisabled: isLoading, action: onRefresh)
                    // 截图：截取 Android 屏幕保存到 Mac（两种视图都显示）
                    if let onScreenshot {
                        if screenshotBusy {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 22, height: 20)
                        } else {
                            IconButton(symbol: "camera.viewfinder",
                                       help: L.s("screenshot.button"),
                                       action: onScreenshot)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
                // 两个工具栏分支锁同一固定高度：文件视图（IconButton 20pt）与
                // 应用视图（搜索框 22pt）自然高度差 2pt，若不锁定会让下方表头
                // /列表起点错开 2px。锁定后表头行严格同一 Y 坐标。
                .frame(height: Self.toolbarHeight, alignment: .bottom)
            } else {
                HStack(spacing: 6) {
                    TextField(L.s("apps.searchPlaceholder"), text: appsSearch)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                    // 仅显示第三方（User）安装的应用
                    if let toggle = userOnlyToggle {
                        Toggle(L.s("apps.userOnly"), isOn: Binding(
                            get: { toggle.isOn },
                            set: { _ in toggle.perform() }))
                            .toggleStyle(.checkbox)
                            .controlSize(.small)
                            .help(L.s("apps.userOnlyHint"))
                    }
                    Spacer()
                    IconButton(symbol: "arrow.clockwise", help: L.s("tooltip.refresh"),
                               isDisabled: appsIsLoading,
                               action: { onRefreshApps?() ?? onRefresh() })
                    // 截图：应用视图同样提供
                    if let onScreenshot {
                        if screenshotBusy {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 22, height: 20)
                        } else {
                            IconButton(symbol: "camera.viewfinder",
                                       help: L.s("screenshot.button"),
                                       action: onScreenshot)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
                .frame(height: Self.toolbarHeight, alignment: .bottom)
            }

            // 表头：文件视图显示名称/大小/修改时间；应用视图显示包名/类型
            if paneMode?.current != .apps {
                HStack(spacing: FileListLayout.spacing) {
                    Color.clear
                        .frame(width: FileListLayout.iconWidth, height: 1)
                    Text(L.s("column.name"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // Size 表头可点击排序，三态循环：默认 → 降序 → 升序 → 默认。
                    // 两个布局要点：
                    // 1) label 内部 maxWidth:.infinity + leading——Button 默认把
                    //    label 在自身 bounds 内居中，外层 frame(alignment:.leading)
                    //    只对齐 Button 整体，管不到内部；不撑满就会右偏 ~(60-内容)/2。
                    // 2) 箭头固定 8pt 槽位常驻（默认态透明占位），排序切换时
                    //    文字起点不动。
                    Button {
                        onToggleSizeSort?()
                    } label: {
                        HStack(spacing: 3) {
                            Text(L.s("column.size"))
                                .fixedSize()
                            Image(systemName: (fileSizeSortAscending ?? false) ? "arrow.up" : "arrow.down")
                                .font(.system(size: 8, weight: .bold))
                                .opacity(fileSizeSortAscending == nil ? 0 : 1)
                                .frame(width: 8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .frame(width: FileListLayout.sizeWidth, alignment: .leading)
                    Text(L.s("column.modified"))
                        .frame(width: FileListLayout.dateWidth, alignment: .leading)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, FileListLayout.hInset)
                .padding(.vertical, 6)
                .background(.bar)
            } else {
                HStack(spacing: FileListLayout.spacing) {
                    Color.clear
                        .frame(width: FileListLayout.iconWidth, height: 1)
                    Text(L.s("apps.packageName"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // Type / Size 表头可点击排序；点击同列翻转方向
                    sortableHeader(L.s("apps.type"), field: .type,
                                   width: 90)
                    sortableHeader(L.s("column.size"), field: .size,
                                   width: FileListLayout.sizeWidth)
                    Text(L.s("apps.actions"))
                        .frame(width: 150, alignment: .leading)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, FileListLayout.hInset)
                .padding(.vertical, 6)
                .background(.bar)
            }

            Divider()

            // 中间列表区：底部留出固定 footerHeight 空间给贴底页脚。
            Group {
                if paneMode?.current == .apps {
                    appsContent
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, Self.footerHeight)
        }
        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
        // 底部贴底页脚（等价绝对定位）：存储条 Y = pane 底边 − 固定偏移，
        // 与上方工具栏/列表高度、是否撑满、按钮是否换行完全解耦。
        // 两栏 pane 等高，故设备信息行/存储条/操作行必然严格落在同一 Y 坐标。
        .overlay(alignment: .bottom) {
            // 底部固定高度页脚：整体贴底、高度恒定。关键——容器 .top 对齐，
            // 且每一行都固定高度，使所有元素位置只由「页脚顶边 + 固定偏移」决定，
            // 与按钮数量/是否换行/信息行是否填充完全无关。两栏 pane 等高，页脚等高，
            // 因此设备信息行 / 存储条 / 操作行必然严格落在同一 Y 坐标。
            VStack(spacing: 0) {
                Rectangle().fill(Color(nsColor: .separatorColor))
                    .frame(height: 1)

                // 信息块：上 padding(7) + 信息槽(16) + 间距(5) + 存储槽(24) + 下 padding(2)
                VStack(alignment: .leading, spacing: 5) {
                    Group {
                        if let deviceInfo {
                            DeviceInfoBarView(info: deviceInfo)
                        } else if let macInfo {
                            MacInfoBarView(info: macInfo)
                        }
                    }
                    .frame(height: 16, alignment: .top)

                    Group {
                        if let storage {
                            StorageBarView(storage: storage)
                        }
                    }
                    .frame(height: 24, alignment: .top)
                }
                .padding(.horizontal, FileListLayout.hInset)
                .padding(.top, 7)
                .padding(.bottom, 2)
                .frame(height: 54, alignment: .top)

                Rectangle().fill(Color(nsColor: .separatorColor))
                    .frame(height: 1)

                // 操作行：固定高 46、.top 对齐；按钮在行内垂直居中。
                // 无论按钮几个、是否换行，行高恒定，不影响上方存储条位置。
                HStack(spacing: 8) {
                    ForEach(actions, id: \.title) { action in
                        Button(action: action.perform) {
                            Label(action.title, systemImage: action.symbol)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!action.isEnabled)
                    }
                    Spacer()
                    if paneMode?.current == .apps {
                        Text(L.f("apps.countFormat", apps.count))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        Text(selection.isEmpty
                             ? L.f("count.itemsFormat", entries.count)
                             : L.f("count.itemsSelectedFormat", entries.count, selection.count))
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 46, alignment: .center)
            }
            .frame(height: Self.footerHeight, alignment: .top)
        }
    }

    /// 顶部工具栏（文件视图图标按钮栏 28pt / 应用视图搜索框栏 30pt）统一固定高度。
    /// 取 32pt 安全容纳两者；锁定后两栏表头行起点严格一致，消除 2px 错位。
    static let toolbarHeight: CGFloat = 32

    /// 底部页脚恒定高度：分隔线(1) + 信息块(54) + 分隔线(1) + 操作行(46) = 102。
    /// 每行均为固定高度，容器 .top 对齐——零 slack、零溢出，两栏严格一致。
    static let footerHeight: CGFloat = 102

    /// 应用视图内容：搜索过滤后的应用列表
    @ViewBuilder
    private var appsContent: some View {
        if appsIsLoading && apps.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                ProgressView()
                    .controlSize(.small)
                Text(L.s("status.loading"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if apps.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 34))
                    .foregroundStyle(.tertiary)
                Text(deviceInfo != nil ? L.s("apps.empty") : L.s("device.disconnected"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 16)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filteredApps) { app in
                        AppRowView(
                            app: app,
                            isBusy: busyApps.contains(app.packageName),
                            isSelected: selection.contains(app.packageName),
                            onExport: { onExportApp?(app) },
                            onUninstall: { onUninstallApp?(app) },
                            onSelect: { selection = [app.packageName] })
                            .padding(.horizontal, FileListLayout.hInset)
                            .padding(.vertical, 2)
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    /// 应用列表按搜索框文本过滤 + 按当前字段排序
    private var filteredApps: [AndroidApp] {
        let q = appsSearch.wrappedValue.trimmingCharacters(in: .whitespaces)
        var result = q.isEmpty
            ? apps
            : apps.filter { $0.packageName.localizedCaseInsensitiveContains(q) }
        // 仅显示第三方（User）安装的应用
        if appsShowUserOnly {
            result = result.filter { !$0.isSystem }
        }
        guard let appSort else { return result }
        let ascending = appSort.ascending
        switch appSort.field {
        case .name:
            return result.sorted {
                ascending
                    ? $0.packageName.localizedCaseInsensitiveCompare($1.packageName) == .orderedAscending
                    : $0.packageName.localizedCaseInsensitiveCompare($1.packageName) == .orderedDescending
            }
        case .type:
            // 系统应用排在前（升序时）；同组按包名稳定排序
            return result.sorted {
                if $0.isSystem != $1.isSystem {
                    return ascending ? $0.isSystem && !$1.isSystem : !$0.isSystem && $1.isSystem
                }
                return $0.packageName.localizedCaseInsensitiveCompare($1.packageName) == .orderedAscending
            }
        case .size:
            // 取不到体积的排末尾
            return result.sorted {
                switch ($0.sizeBytes, $1.sizeBytes) {
                case let (a?, b?):
                    return ascending ? a < b : a > b
                case (_, nil):
                    return true
                case (nil, _):
                    return false
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if isLoading && entries.isEmpty {
            VStack(spacing: 10) {
                Spacer()
                ProgressView()
                    .controlSize(.small)
                Text(L.s("status.loading"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30))
                    .foregroundStyle(.orange)
                Text(error.localizedDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Button(L.s("action.retry"), action: onRefresh)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    if showsSetupGuide, let onOpenSettings {
                        Button(L.s("adb.settings"), action: onOpenSettings)
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                }
                if showsSetupGuide, let guideExpanded {
                    ADBSetupDisclosure(expanded: guideExpanded, compact: true)
                        .padding(.top, 6)
                        .frame(maxWidth: 420, alignment: .leading)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 16)
        } else if entries.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Image(systemName: symbol)
                    .font(.system(size: 34))
                    .foregroundStyle(.tertiary)
                Text(emptyTitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if !emptySubtitle.isEmpty {
                    Text(emptySubtitle)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 16)
        } else {
            // 用 ScrollView + LazyVStack 自绘列表：List 会附加行内缩，
            // 使固定列宽被压缩、列起点与表头错开；自绘可保证逐列精确对齐。
            // LazyVStack 保持懒加载（仅渲染可见行），点击监视器行为不变。
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(entries) { entry in
                        FileRowView(
                            entry: entry,
                            rowID: paneID + "/" + entry.name,
                            onSelect: { onSelect(entry) },
                            onOpen: { onOpen(entry) })
                            .padding(.horizontal, FileListLayout.hInset)
                            .padding(.vertical, 2)
                            .background(
                                selection.contains(entry.name)
                                    ? Color.accentColor.opacity(0.22)
                                    : Color.clear)
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

/// 文件列表的列布局常量：表头与数据行共用，保证逐列左对齐
enum FileListLayout {
    /// 行/表头左右内边距（listRowInsets 与表头 padding 必须一致）
    static let hInset: CGFloat = 14
    /// 图标列宽（表头用等宽占位，使“名称”与行内文件名对齐）
    static let iconWidth: CGFloat = 18
    /// 列间距
    static let spacing: CGFloat = 8
    static let sizeWidth: CGFloat = 60
    /// 修改时间列宽：yyyy-MM-dd HH:mm:ss 最宽数字组合实测 109.8pt（caption 10pt），
    /// 留 8pt 余量取 118；富余宽度让给名称弹性列。
    static let dateWidth: CGFloat = 118
}

/// 行点击：用 NSView 直接接收 mouseDown，命中由 hitTest 决定，
/// 无需任何坐标换算，因此不会选错行；clickCount 区分单击/双击，无手势竞争延迟。
struct RowClickView: NSViewRepresentable {
    let onSingle: () -> Void
    let onDouble: () -> Void

    func makeNSView(context: Context) -> ClickView {
        let v = ClickView()
        v.onSingle = onSingle
        v.onDouble = onDouble
        return v
    }

    func updateNSView(_ nsView: ClickView, context: Context) {
        nsView.onSingle = onSingle
        nsView.onDouble = onDouble
    }

    final class ClickView: NSView {
        var onSingle: () -> Void = {}
        var onDouble: () -> Void = {}

        // hitTest 传入的 point 已是父视图坐标系，直接转自身坐标判定；
        // 不可再 convert(from: superview)，那会转换两次导致永不命中。
        override func hitTest(_ point: NSPoint) -> NSView? {
            bounds.contains(convert(point, from: superview)) ? self : nil
        }

        // 窗口非激活时首次点击即生效（macOS 常规行为）
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount >= 2 { onDouble() } else { onSingle() }
        }

        // 不拦截右键/滚动，交还给系统
        override func rightMouseDown(with event: NSEvent) { nextResponder?.rightMouseDown(with: event) }
    }
}

struct FileRowView: View {
    let entry: FileEntry
    var rowID: String = ""
    var onSelect: () -> Void = {}
    var onOpen: () -> Void = {}

    var body: some View {
        HStack(spacing: FileListLayout.spacing) {
            Image(systemName: entrySymbol(entry))
                .frame(width: FileListLayout.iconWidth)
                .foregroundStyle(entry.isDirectory ? Color.accentColor : Color.secondary)
            Text(entry.name)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(entrySizeText(entry))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: FileListLayout.sizeWidth, alignment: .leading)
            Text(entryDateText(entry))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: FileListLayout.dateWidth, alignment: .leading)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        // 每行自己接收点击：命中由 AppKit 的 hitTest 决定，天然精确。
        // 不再用「全局坐标换算 + 遍历 frame 找命中」——那套做法在窗口移动、
        // 滚动、视图重建后容易偏差，表现为选错行/高亮错位。
        .overlay(
            RowClickView(onSingle: onSelect, onDouble: onOpen)
        )
        .help(entry.isDirectory || entry.isSymlink ? L.s("tooltip.open") : entry.name)
    }
}


// MARK: - 传输面板

// MARK: - 面板视图切换（扁平分段）

/// 文件/应用 视图切换：扁平分段样式。
/// 相邻两段的相接边不圆角（中间直角、外侧跟随整体圆角），段间无间隙，整体尺寸偏小。
struct PaneSegmentedControl: View {
    let current: AndroidPaneMode
    let onChange: (AndroidPaneMode) -> Void

    /// 整体高度（比系统 segmented 更小）
    private let height: CGFloat = 22
    /// 外框整体圆角
    private let outerRadius: CGFloat = 6

    var body: some View {
        HStack(spacing: 0) {
            segment(.files, title: L.s("pane.filesTab"), symbol: "folder",
                    isFirst: true)
            segment(.apps, title: L.s("pane.appsTab"), symbol: "square.grid.2x2",
                    isFirst: false)
        }
        .background(
            RoundedRectangle(cornerRadius: outerRadius)
                .fill(Color.primary.opacity(0.05)))
        .overlay(
            RoundedRectangle(cornerRadius: outerRadius)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }

    @ViewBuilder
    private func segment(_ mode: AndroidPaneMode, title: String,
                         symbol: String, isFirst: Bool) -> some View {
        let isSelected = current == mode
        // 相接边保持直角（半径 0），只有最外侧的两个角跟随整体圆角；
        // 这样两段之间没有间隙、也没有内凹圆角，呈现扁平分段。
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? outerRadius : 0,
            bottomLeadingRadius: isFirst ? outerRadius : 0,
            bottomTrailingRadius: isFirst ? 0 : outerRadius,
            topTrailingRadius: isFirst ? 0 : outerRadius)
        Button {
            if !isSelected { onChange(mode) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 10))
                Text(title)
                    .font(.caption)
            }
            .frame(height: height)
            .frame(minWidth: 64)
            .background(
                shape.fill(isSelected ? Color.primary.opacity(0.14) : Color.clear))
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
        .contentShape(shape)
    }
}

// MARK: - Android 应用图标（用户提供的 SVG）

/// 从 app bundle 加载 android-app.svg 并缓存。NSImage 原生支持 SVG。
/// 失败时回退到 SF Symbol "app"，保证 UI 不缺图标。
enum AndroidAppIcon {
    static let fallbackSymbol = "app"

    static func image() -> NSImage {
        if let cached = cached { return cached }
        let img = Bundle.main
            .url(forResource: "android-app", withExtension: "svg")
            .flatMap { NSImage(contentsOf: $0) }
        let resolved = img ?? NSImage(systemSymbolName: fallbackSymbol, accessibilityDescription: nil) ?? NSImage()
        cached = resolved
        return resolved
    }

    private static var cached: NSImage?
}

/// 应用列表单行：图标徽章 + 包名 + 系统/第三方标识 + 体积 + 导出/卸载按钮
struct AppRowView: View {
    let app: AndroidApp
    let isBusy: Bool
    let isSelected: Bool
    let onExport: () -> Void
    let onUninstall: () -> Void
    let onSelect: () -> Void
    @ObservedObject private var hover = HoverState()

    /// 图标：系统应用用 SF Symbol 盾牌，第三方用用户提供的 Android 机器人 SVG
    private var iconColor: Color { app.isSystem ? .secondary : .accentColor }

    @ViewBuilder
    private var iconBadge: some View {
        if app.isSystem {
            // 系统应用：SF Symbol 盾牌（灰色徽章）
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.secondary.opacity(0.10))
                Image(systemName: "shield")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 22, height: 22)
        } else {
            // 第三方应用：Android 机器人 SVG（强调色徽章，图形染色为强调色）
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color.accentColor.opacity(0.16))
                Image(nsImage: AndroidAppIcon.image())
                    .resizable()
                    .renderingMode(.template)
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 15, height: 15)
            }
            .frame(width: 22, height: 22)
        }
    }

    var body: some View {
        HStack(spacing: FileListLayout.spacing) {
            iconBadge

            Text(app.packageName)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(app.packageName)

            // 加载中：包名后的固定槽位 + 渐隐，避免行内元素跳动/闪动。
            ZStack {
                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .transition(.opacity)
                }
            }
            .frame(width: 16, height: 16)
            .animation(.easeInOut(duration: 0.15), value: isBusy)

            Spacer(minLength: 8)

            Text(app.isSystem ? L.s("apps.typeSystem") : L.s("apps.typeUser"))
                .font(.caption)
                .foregroundStyle(app.isSystem ? .tertiary : .secondary)
                .frame(width: 90, alignment: .leading)
            Text(app.sizeBytes.map(storageSizeText) ?? "—")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: FileListLayout.sizeWidth, alignment: .leading)
            HStack(spacing: 6) {
                Button {
                    onExport()
                } label: {
                    Label(L.s("apps.export"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(isBusy)
                .help(L.s("apps.export"))

                Button {
                    onUninstall()
                } label: {
                    Label(L.s("apps.uninstall"), systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(isBusy || app.isSystem)
                .help(app.isSystem ? L.s("apps.systemNoUninstall") : "")
            }
            .frame(width: 150, alignment: .leading)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
        )
        .onTapGesture { onSelect() }
        .onHover { hover.hovering = $0 }
    }
}

struct TransferPanelView: View {
    @ObservedObject var transfers: TransferManager

    var body: some View {
        if !transfers.items.isEmpty {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 8) {
                    Text(L.s("transfer.title"))
                        .font(.caption.bold())
                    if transfers.activeCount > 0 {
                        Text(L.f("count.itemsFormat", transfers.activeCount))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L.s("action.clear")) { transfers.clearFinished() }
                        .buttonStyle(.borderless)
                        .focusable(false)
                        .font(.caption)
                        .disabled(transfers.items.allSatisfy {
                            $0.state == .queued || $0.state == .running
                        })
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)

                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(transfers.items) { item in
                            TransferRowView(item: item)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
                }
                .frame(maxHeight: 132)
            }
            .background(.bar)
        }
    }
}

struct TransferRowView: View {
    let item: TransferItem

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.direction == .upload ? "arrow.up.circle" : "arrow.down.circle")
                .foregroundStyle(stateColor)
            Text(item.name)
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(item.name)
            // 布局优先级：文件名用 Spacer(minLength:) 推开，Group 内的进度条按最小宽度排列，
            // 整行通过 VStack .frame(maxWidth: .infinity) 撑满容器，右侧不再留大片空白。
            Group {
                switch item.state {
                case .queued:
                    Text(L.s("transfer.queued"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .running:
                    if let progress = item.progress {
                        HStack(spacing: 8) {
                            ProgressView(value: progress)
                                .frame(minWidth: 120)
                            Text("\(Int(progress * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 40, alignment: .trailing)
                        }
                    } else {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.mini)
                            Text(L.s("transfer.running"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                case .done:
                    Text(item.message ?? L.s("status.done"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                case .failed:
                    Text(item.message ?? L.s("status.failed"))
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 8)
            if item.state == .done {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else if item.state == .failed {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var stateColor: Color {
        switch item.state {
        case .done: return .green
        case .failed: return .orange
        default: return .secondary
        }
    }
}