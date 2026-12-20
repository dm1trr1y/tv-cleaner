// TV Cleaner для macOS — очистка Google TV на Xiaomi TV A Pro через ADB.
// SwiftUI, macOS 12+. Собирается скриптом build.command (нужны Command Line Tools).
// Главный экран (лаунчер) программа не трогает никогда.

import SwiftUI
import AppKit

// MARK: - Данные

struct PkgGroup {
    let name: String
    let def: Bool
    let desc: String
    let pkgs: [(String, String)]
}

let kGroups: [PkgGroup] = [
    PkgGroup(name: "Реклама и рекомендации Xiaomi", def: true,
             desc: "Xiaomi TV+, Mi Channel, вкладка и ряды Xiaomi на главном экране. Безопасно.",
             pkgs: [("com.mitv.tvhome.mitvplus", "Xiaomi TV+"), ("com.mitv.tvhome.michannel", "Mi Channel"),
                    ("com.mitv.tvhome.oemtab", "Вкладка Xiaomi на главном экране"), ("com.mitv.tvhome.atv", "Интеграция Xiaomi в главный экран")]),
    PkgGroup(name: "Телеметрия Xiaomi", def: true,
             desc: "Сбор статистики и аналитики. На работу ТВ не влияет.",
             pkgs: [("com.miui.tv.analytics", "Аналитика MIUI TV"), ("com.xiaomi.statistic", "Статистика Xiaomi")]),
    PkgGroup(name: "Прочие сервисы Xiaomi", def: true,
             desc: "Демо-режим магазина, инструкция, сценарии, Mi Connect, юридические тексты, TV Manager.",
             pkgs: [("com.xiaomi.floatingframe", "Демо-режим для магазинов"), ("com.xiaomi.mitv.manualhelp", "Электронная инструкция"),
                    ("com.xiaomi.mitv.scenemode", "Режимы-сценарии"), ("com.xiaomi.mi_connect_service", "Mi Connect"),
                    ("com.xiaomo.tv.milegal", "Юридическая информация"), ("com.xiaomi.mitv.tvmanager", "TV Manager")]),
    PkgGroup(name: "Медиа Xiaomi: флешки, галерея, музыка", def: false,
             desc: "Внимание: без «Медиа-проводника» фильмы и фото с флешки не откроются, пока не поставите VLC из Google Play.",
             pkgs: [("com.xiaomi.mitv.mediaexplorer", "Медиа-проводник (флешки)"), ("com.mitv.gallery", "Галерея"), ("com.xiaomi.mimusic2", "Музыка Xiaomi")]),
    PkgGroup(name: "Miracast: повтор экрана с Android", def: false,
             desc: "Повтор экрана телефона по Miracast. Chromecast остаётся и работает.",
             pkgs: [("com.xiaomi.mitv.smartshare", "Повтор экрана"), ("com.xiaomi.wfdsinkhelperservice", "Помощник Miracast")]),
    PkgGroup(name: "AirPlay: iPhone и Mac", def: false,
             desc: "Трансляция с устройств Apple на ТВ. Если пользуетесь AirPlay с этого Mac или iPhone — не удаляйте.",
             pkgs: [("com.mediatek.AirplayAPK", "AirPlay"), ("com.mediatek.airplaydaemon", "Служба AirPlay"), ("com.mediatek.partner.airplay_sys", "Системный AirPlay")]),
    PkgGroup(name: "Тюнеры и эфирное ТВ", def: false,
             desc: "Внимание: эфирное и кабельное ТВ (антенна) перестанет работать. HDMI не затрагивается.",
             pkgs: [("com.mediatek.dtv.tvinput.dvbtuner", "Тюнер DVB (эфир и кабель в Европе)"), ("com.mediatek.dtv.tvinput.atsctuner", "Тюнер ATSC (США)"),
                    ("com.mediatek.dtv.tvinput.isdbtuner", "Тюнер ISDB (Япония)"), ("com.iwedia.tvinput", "Тюнер ATSC 3.0"), ("com.mitv.livetv.ci_mediatek", "CI-модуль")]),
    PkgGroup(name: "Лишнее от Google", def: true,
             desc: "Play Игры, YouTube Music, сервис печати, TalkBack (озвучка экрана для незрячих).",
             pkgs: [("com.google.android.play.games", "Google Play Игры"), ("com.google.android.youtube.tvmusic", "YouTube Music"),
                    ("com.android.printspooler", "Сервис печати"), ("com.google.android.marvin.talkback", "TalkBack")]),
    PkgGroup(name: "Заставка Ambient mode", def: false,
             desc: "Заставка Google с фото и погодой. Нагружает систему; вместо неё будет простая заставка.",
             pkgs: [("com.google.android.apps.tv.dreamx", "Ambient mode")]),
    PkgGroup(name: "Предустановленные приложения", def: false,
             desc: "Отметьте только то, чем не пользуетесь. С пометкой «только из Google Play» — вернуть можно лишь установкой из Google Play.",
             pkgs: [("com.amazon.amazonvideo.livingroom", "Prime Video"), ("com.netflix.ninja", "Netflix"), ("com.spotify.tv.android", "Spotify"),
                    ("com.megogo.application", "Megogo"), ("com.tvp.vodtv.tv", "TVP VOD"), ("pl.tvn.player.tv", "Player (TVN)"), ("com.tcl.browser", "Браузер TCL")]),
]

let kProtectedExact: Set<String> = [
    "com.google.android.apps.tv.launcherx", "com.google.android.tungsten.setupwraith", "com.android.vending",
    "com.google.android.gms", "com.google.android.gsf", "com.google.android.katniss", "com.google.android.tv.remote.service",
    "com.google.android.apps.mediashell", "com.google.android.youtube.tv", "com.android.systemui", "com.android.tv.settings",
    "com.android.shell", "com.mi.bluetooth", "com.xiaomi.tvqs.overseas.y24", "mitv.service", "com.mitv.livetv", "com.mediatek.tis",
    "com.mediatek.tv.agent", "com.mitv.setup", "com.mitv.upgrader", "com.xiaomi.mitv.updateservice", "com.mediatek.tv.systemupdater",
    "com.android.bluetooth", "com.google.android.packageinstaller", "com.google.android.permissioncontroller",
    "com.google.android.webview", "com.google.android.inputmethod.latin", "com.android.providers.tv",
]
let kProtectedPattern = "launcher|setupwraith|settings|systemui|inputmethod|permissioncontroller|packageinstaller|providers\\.|bluetooth|tvqs|vending|\\.gms$|\\.gsf$|katniss|webview"

func isProtected(_ p: String) -> Bool {
    return kProtectedExact.contains(p) || p.range(of: kProtectedPattern, options: .regularExpression) != nil
}

/// Первая группа захвата регулярки (или nil)
func capture(_ pattern: String, _ text: String, _ group: Int = 1) -> String? {
    guard let rx = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return nil }
    let ns = text as NSString
    guard let m = rx.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges > group else { return nil }
    let r = m.range(at: group)
    return r.location == NSNotFound ? nil : ns.substring(with: r)
}

func parsePkgs(_ s: String) -> Set<String> {
    var out = Set<String>()
    for line in s.split(separator: "\n") {
        let l = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if l.hasPrefix("package:") { out.insert(String(l.dropFirst("package:".count))) }
    }
    return out
}

struct AdbResult {
    var code: Int32
    var out: String
    var timedOut: Bool
}

final class OutBuffer: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    func snapshot() -> Data { lock.lock(); defer { lock.unlock() }; return data }
}

/// Запуск процесса с таймаутом. Не ждём EOF пайпа: сервер adb при старте
/// наследует его и держит открытым — readToEnd завис бы навсегда.
func runProcess(_ path: String, _ args: [String], timeout: Double) -> AdbResult {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    p.standardInput = FileHandle.nullDevice
    let buf = OutBuffer()
    pipe.fileHandleForReading.readabilityHandler = { h in buf.append(h.availableData) }
    do { try p.run() } catch {
        pipe.fileHandleForReading.readabilityHandler = nil
        return AdbResult(code: -2, out: "adb не запускается: \(error.localizedDescription)", timedOut: false)
    }
    let deadline = Date().addingTimeInterval(timeout)
    while p.isRunning && Date() < deadline { usleep(30_000) }
    var timedOut = false
    if p.isRunning { p.terminate(); timedOut = true }
    usleep(150_000) // дочитать хвост вывода
    pipe.fileHandleForReading.readabilityHandler = nil
    let out = String(data: buf.snapshot(), encoding: .utf8) ?? ""
    return AdbResult(code: timedOut ? -1 : p.terminationStatus, out: timedOut ? "timeout" : out.trimmingCharacters(in: .whitespacesAndNewlines), timedOut: timedOut)
}

// MARK: - Модель

struct VisibleItem: Identifiable { let id: String; let label: String; let note: String }
struct VisibleGroup: Identifiable { let id: Int; let name: String; let desc: String; let items: [VisibleItem] }

@MainActor
final class Model: ObservableObject {
    @Published var ip = ""
    @Published var port = ""
    @Published var pairPort = ""
    @Published var code = ""
    @Published var status = "Подготовьте ТВ (кнопка «Пошаговая помощь»), затем нажмите «Найти» или впишите данные вручную."
    @Published var statusColor = Color.secondary
    @Published var pillText = "не подключено"
    @Published var pillColor = Color.secondary
    @Published var busy = false
    @Published var progress: Double = 0
    @Published var anim = true
    @Published var bro = true
    @Published var groups: [VisibleGroup] = []
    @Published var checks: [String: Bool] = [:]
    @Published var expanded: Set<Int> = []
    @Published var showHelp = false

    var target: String?
    var serial = "tv"
    var installed = Set<String>(), thirdParty = Set<String>(), disabled = Set<String>()
    var beforeMem = -1, beforeCount = -1

    let dataDir: URL
    let adbPath: String
    let logURL: URL
    let settingsURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        dataDir = base.appendingPathComponent("TVCleaner", isDirectory: true)
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        adbPath = dataDir.appendingPathComponent("platform-tools/adb").path
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmmss"
        logURL = dataDir.appendingPathComponent("log_\(f.string(from: Date())).txt")
        settingsURL = dataDir.appendingPathComponent("settings.txt")
        let firstRun = !FileManager.default.fileExists(atPath: settingsURL.path)
        loadSettings()
        log("Старт. Данные: \(dataDir.path)")
        if firstRun { showHelp = true }
    }

    // ---------------------------------------------------------------- helpers
    func log(_ m: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        let line = "\(f.string(from: Date()))  \(m)\n"
        if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
        else { try? line.data(using: .utf8)!.write(to: logURL) }
    }

    func setStatus(_ t: String, _ c: Color) { status = t; statusColor = c; log("STATUS: \(t)") }
    func setPill(_ t: String, _ c: Color) { pillText = t; pillColor = c }

    func alert(_ text: String, warn: Bool = false) {
        let a = NSAlert()
        a.messageText = "TV Cleaner"
        a.informativeText = text
        a.alertStyle = warn ? .warning : .informational
        a.addButton(withTitle: "OK")
        a.runModal()
    }

    func ask(_ text: String) -> Bool {
        let a = NSAlert()
        a.messageText = "TV Cleaner"
        a.informativeText = text
        a.addButton(withTitle: "Да")
        a.addButton(withTitle: "Нет")
        return a.runModal() == .alertFirstButtonReturn
    }

    func loadSettings() {
        guard let s = try? String(contentsOf: settingsURL, encoding: .utf8) else { return }
        for l in s.split(separator: "\n") {
            if l.hasPrefix("ip=") { ip = String(l.dropFirst(3)) }
            if l.hasPrefix("port=") { port = String(l.dropFirst(5)) }
        }
    }

    func saveSettings() {
        try? "ip=\(ip.trimmingCharacters(in: .whitespaces))\nport=\(port.trimmingCharacters(in: .whitespaces))\n".write(to: settingsURL, atomically: true, encoding: .utf8)
    }

    func adb(_ args: [String], timeout: Double = 30, noDevice: Bool = false) async -> AdbResult {
        var all: [String] = []
        if !noDevice, let t = target { all += ["-s", t] }
        all += args
        let argv = all
        let path = adbPath
        let r = await Task.detached { runProcess(path, argv, timeout: timeout) }.value
        let short = r.out.count > 300 ? String(r.out.prefix(300)) + "…" : r.out
        log("adb \(argv.joined(separator: " ")) -> [\(r.code)] \(short.replacingOccurrences(of: "\n", with: " | "))")
        return r
    }

    func sh(_ cmd: String, timeout: Double = 30) async -> AdbResult { return await adb(["shell", cmd], timeout: timeout) }

    func run(_ work: @escaping () async -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            await work()
            busy = false
            progress = 0
        }
    }

    // ---------------------------------------------------------------- ADB
    func ensureAdb() async -> Bool {
        if FileManager.default.isExecutableFile(atPath: adbPath) { return true }
        if !ask("Для работы нужен ADB — официальный инструмент Google (около 10 МБ).\n\nСкачать его сейчас с dl.google.com?") { return false }
        setStatus("Скачиваю ADB…", .accentColor)
        let url = URL(string: "https://dl.google.com/android/repository/platform-tools-latest-darwin.zip")!
        do {
            let (tmp, resp) = try await URLSession.shared.download(from: url)
            if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw NSError(domain: "HTTP", code: h.statusCode) }
            let zip = dataDir.appendingPathComponent("platform-tools.zip")
            try? FileManager.default.removeItem(at: zip)
            try FileManager.default.moveItem(at: tmp, to: zip)
            try? FileManager.default.removeItem(at: dataDir.appendingPathComponent("platform-tools"))
            let dir = dataDir.path
            let z = zip.path
            let unz = await Task.detached { runProcess("/usr/bin/ditto", ["-x", "-k", z, dir], timeout: 120) }.value
            log("unzip -> \(unz.code) \(unz.out)")
            _ = await Task.detached { runProcess("/usr/bin/xattr", ["-dr", "com.apple.quarantine", dir + "/platform-tools"], timeout: 30) }.value
            try? FileManager.default.removeItem(at: zip)
        } catch {
            log("ADB download error: \(error)")
            setStatus("Не удалось скачать ADB.", .red)
            alert("Не удалось скачать ADB:\n\(error.localizedDescription)\n\nСкачайте вручную:\nhttps://dl.google.com/android/repository/platform-tools-latest-darwin.zip\nи распакуйте папку platform-tools сюда:\n\(dataDir.path)", warn: true)
            return false
        }
        guard FileManager.default.isExecutableFile(atPath: adbPath) else {
            alert("Архив скачан, но adb в нём не найден.", warn: true); return false
        }
        setStatus("ADB готов.", .green)
        return true
    }

    func findTv() async {
        guard await ensureAdb() else { return }
        setStatus("Ищу телевизор в сети…", .accentColor)
        _ = await adb(["start-server"], timeout: 30, noDevice: true)
        var found = false
        for _ in 0..<5 where !found {
            let r = await adb(["mdns", "services"], timeout: 10, noDevice: true)
            for line in r.out.split(separator: "\n").map(String.init) {
                if let a = capture("_adb-tls-connect\\S*\\s+(\\d+\\.\\d+\\.\\d+\\.\\d+):(\\d+)", line), let b = capture("_adb-tls-connect\\S*\\s+(\\d+\\.\\d+\\.\\d+\\.\\d+):(\\d+)", line, 2) {
                    ip = a; port = b; found = true
                }
                if let a = capture("_adb-tls-pairing\\S*\\s+(\\d+\\.\\d+\\.\\d+\\.\\d+):(\\d+)", line), let b = capture("_adb-tls-pairing\\S*\\s+(\\d+\\.\\d+\\.\\d+\\.\\d+):(\\d+)", line, 2) {
                    ip = a; pairPort = b; found = true
                }
            }
            if !found { try? await Task.sleep(nanoseconds: 1_500_000_000) }
        }
        if found { setStatus("Телевизор найден. При первом подключении — «Сопряжение», затем «Подключить».", .green) }
        else { setStatus("Автопоиск не нашёл ТВ — впишите IP и порты с экрана «Беспроводная отладка». Проверьте и разрешение «Локальная сеть» (шаг 2 помощи).", .orange) }
    }

    func pairTv() async {
        guard await ensureAdb() else { return }
        let i = ip.trimmingCharacters(in: .whitespaces), pp = pairPort.trimmingCharacters(in: .whitespaces), c = code.trimmingCharacters(in: .whitespaces)
        if i.isEmpty || pp.isEmpty || c.isEmpty {
            alert("Для сопряжения нужны IP, порт сопряжения и 6-значный код.\n\nНа ТВ: Для разработчиков → Беспроводная отладка → «Сопряжение устройства с кодом».")
            return
        }
        setStatus("Сопряжение…", .accentColor)
        let r = await adb(["pair", "\(i):\(pp)", c], timeout: 30, noDevice: true)
        if r.out.contains("Successfully paired") {
            setStatus("Сопряжение выполнено. Впишите «Порт подключения» (он другой) и нажмите «Подключить».", .green)
        } else {
            setStatus("Сопряжение не удалось.", .red)
            alert("Сопряжение не удалось:\n\(r.out)\n\nЧастые причины:\n• код устарел — откройте окно с кодом на ТВ заново;\n• порт сопряжения и порт подключения перепутаны;\n• Mac и ТВ в разных сетях (гостевой Wi-Fi, VPN);\n• приложению запрещена «Локальная сеть» (Системные настройки → Конфиденциальность и безопасность → Локальная сеть).", warn: true)
        }
    }

    func connect(quiet: Bool) async -> Bool {
        guard await ensureAdb() else { return false }
        let i = ip.trimmingCharacters(in: .whitespaces)
        var p = port.trimmingCharacters(in: .whitespaces)
        if p.isEmpty { p = "5555" }
        if i.range(of: "^\\d{1,3}(\\.\\d{1,3}){3}$", options: .regularExpression) == nil {
            if !quiet { alert("Введите IP телевизора, например 192.168.0.87") }
            return false
        }
        let t = "\(i):\(p)"
        _ = await adb(["start-server"], timeout: 30, noDevice: true)
        _ = await adb(["disconnect", t], timeout: 8, noDevice: true)
        let r = await adb(["connect", t], timeout: 20, noDevice: true)
        if !r.out.contains("connected to") {
            if !quiet {
                setStatus("Не удалось подключиться.", .red)
                alert("Не удалось подключиться к \(t)\n\(r.out)\n\nПроверьте:\n• ТВ включён (не в режиме ожидания) и в той же сети;\n• «Беспроводная отладка» включена — после перезагрузки ТВ она часто выключается, а порт меняется;\n• при первом подключении сначала нужно «Сопряжение»;\n• указан порт подключения, а не порт сопряжения;\n• приложению разрешена «Локальная сеть» в настройках macOS.", warn: true)
            }
            return false
        }
        target = t
        for n in 0..<30 {
            let s = await adb(["get-state"], timeout: 8)
            if s.out.hasPrefix("device") { saveSettings(); return true }
            if n == 0 && !quiet { setStatus("Подтвердите на ТВ «Разрешить отладку» — отметьте «Всегда» и нажмите ОК.", .orange) }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        target = nil
        if !quiet { setStatus("ТВ не разрешил отладку.", .red); alert("Телевизор не подтвердил подключение. Нажмите «Подключить» ещё раз и подтвердите запрос на экране ТВ.") }
        return false
    }

    func ensureConnected() async -> Bool {
        if target != nil {
            let s = await adb(["get-state"], timeout: 8)
            if s.out.hasPrefix("device") { return true }
        }
        log("Связь потеряна, переподключаюсь…")
        return await connect(quiet: true)
    }

    func memAvailMB() async -> Int {
        let r = await sh("cat /proc/meminfo", timeout: 10)
        if let v = capture("MemAvailable:\\s+(\\d+)", r.out), let k = Int(v) { return k / 1024 }
        return -1
    }

    func readPackages() async {
        installed = parsePkgs(await sh("pm list packages --user 0").out)
        thirdParty = parsePkgs(await sh("pm list packages -3 --user 0").out)
        disabled = parsePkgs(await sh("pm list packages -d --user 0").out)
    }

    func connectAndScan() async {
        setStatus("Подключаюсь…", .accentColor)
        guard await connect(quiet: false) else { return }
        let model = await sh("getprop ro.product.model", timeout: 10).out
        let ver = await sh("getprop ro.build.version.release", timeout: 10).out
        let ser = await sh("getprop ro.serialno", timeout: 10).out.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "", options: .regularExpression)
        if !ser.isEmpty { serial = ser }
        let mem = await memAvailMB()
        await readPackages()
        if installed.count < 20 {
            target = nil
            setStatus("Подключено, но список приложений не прочитался.", .red)
            alert("Не удалось получить список приложений. Переподключитесь и попробуйте снова.", warn: true)
            return
        }
        beforeMem = mem; beforeCount = installed.count
        if !model.hasPrefix("MiTV") {
            alert("Модель ТВ: «\(model)».\nПрограмма сделана для Xiaomi TV A Pro (Google TV). Будут показаны только найденные на этом ТВ приложения, но будьте внимательнее с галочками.", warn: true)
        }
        fillGroups()
        setStatus("Подключено: \(model), Android \(ver). Свободно ОЗУ ≈ \(mem) МБ, приложений: \(installed.count).", .green)
        setPill("подключено \(target ?? "")", .green)
    }

    // ---------------------------------------------------------------- список
    func fillGroups() {
        var vis: [VisibleGroup] = []
        var ch: [String: Bool] = [:]
        for (gi, g) in kGroups.enumerated() {
            let present = g.pkgs.filter { installed.contains($0.0) && !isProtected($0.0) }
            if present.isEmpty { continue }
            let items = present.map { p -> VisibleItem in
                var note = p.0
                if thirdParty.contains(p.0) { note += "  ·  вернуть только из Google Play" }
                if disabled.contains(p.0) { note += "  ·  уже отключено" }
                ch[p.0] = g.def || p.0 == "com.amazon.amazonvideo.livingroom"
                return VisibleItem(id: p.0, label: p.1, note: note)
            }
            vis.append(VisibleGroup(id: gi, name: g.name, desc: g.desc, items: items))
        }
        groups = vis
        checks = ch
        expanded = Set(vis.map { $0.id })
    }

    func itemBinding(_ id: String) -> Binding<Bool> {
        return Binding(get: { self.checks[id] ?? false }, set: { self.checks[id] = $0 })
    }

    func groupBinding(_ g: VisibleGroup) -> Binding<Bool> {
        return Binding(get: { g.items.allSatisfy { self.checks[$0.id] ?? false } },
                       set: { v in for it in g.items { self.checks[it.id] = v } })
    }

    func checkedPkgs() -> [String] {
        var l: [String] = []
        for g in groups { for it in g.items where checks[it.id] == true && !isProtected(it.id) { l.append(it.id) } }
        return l
    }

    // ---------------------------------------------------------------- очистка
    func looksDisconnected(_ r: AdbResult) -> Bool {
        return r.timedOut || r.out.range(of: "device offline|not found|no devices|error: closed|cannot connect", options: .regularExpression) != nil
    }

    func clean() async {
        guard target != nil else { alert("Сначала подключитесь к телевизору (шаг 1)."); return }
        let pkgs = checkedPkgs()
        if pkgs.isEmpty && !anim && !bro { alert("Ничего не отмечено."); return }
        var q = "Будет удалено приложений: \(pkgs.count).\n"
        if anim { q += "Анимации будут ускорены в 2 раза.\n" }
        q += "\nГлавный экран, Google Play, YouTube, Chromecast, голосовой поиск, пульт и настройки не затрагиваются.\nВсё удалённое возвращается кнопкой «Вернуть всё».\n\nПродолжить?"
        guard ask(q) else { return }
        guard await ensureConnected() else { alert("Нет связи с ТВ. Подключитесь заново."); return }

        let f = DateFormatter(); f.dateFormat = "yyyyMMdd_HHmmss"
        let backup = dataDir.appendingPathComponent("backup_\(serial)_\(f.string(from: Date())).txt")
        var removed = 0, disabledN = 0, skipped = 0, failed = 0, i = 0
        for p in pkgs {
            setStatus("Удаляю \(p)…", .accentColor)
            var r = await sh("pm uninstall --user 0 \(p)", timeout: 40)
            if looksDisconnected(r) {
                if await ensureConnected() { r = await sh("pm uninstall --user 0 \(p)", timeout: 40) }
                else {
                    setStatus("Связь с ТВ потеряна — процесс остановлен.", .red)
                    setPill("нет связи", .red)
                    target = nil
                    alert("Связь с телевизором пропала. Сделано: удалено \(removed), отключено \(disabledN).\n\nНичего не повреждено. Подключитесь заново и нажмите «Очистить» ещё раз — уже удалённое будет пропущено.", warn: true)
                    return
                }
            }
            let method: String
            if r.out.contains("Success") { method = "uninstalled"; removed += 1 }
            else if r.out.contains("not installed") { method = "skipped"; skipped += 1 }
            else {
                let d = await sh("pm disable-user --user 0 \(p)", timeout: 30)
                if d.out.contains("disabled") { method = "disabled"; disabledN += 1 } else { method = "failed"; failed += 1 }
            }
            let line = "\(p)\t\(method)\n"
            if let h = try? FileHandle(forWritingTo: backup) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
            else { try? line.data(using: .utf8)!.write(to: backup) }
            log("\(p) → \(method)")
            i += 1
            progress = Double(i) / Double(max(1, pkgs.count))
        }

        if anim {
            setStatus("Ускоряю анимации…", .accentColor)
            for k in ["window_animation_scale", "transition_animation_scale", "animator_duration_scale"] {
                _ = await sh("settings put global \(k) 0.5", timeout: 10)
            }
        }
        let openBro = bro && !installed.contains("com.phlox.tvwebbrowser")
        if openBro { _ = await sh("am start -a android.intent.action.VIEW -d 'market://details?id=com.phlox.tvwebbrowser'", timeout: 15) }

        setStatus("Считаю результат…", .accentColor)
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        let after = await memAvailMB()
        await readPackages()
        fillGroups()

        let memLine = (beforeMem > 0 && after > 0)
            ? "Свободная ОЗУ: было ≈ \(beforeMem) МБ → стало ≈ \(after) МБ (точнее — после перезагрузки ТВ)"
            : "Свободную ОЗУ измерить не удалось."
        var rep = "Готово!\n\nУдалено: \(removed)\nОтключено: \(disabledN)\nУже не было: \(skipped)\nНе получилось: \(failed)\nПриложений: было \(beforeCount) → стало \(installed.count)\n\(memLine)\n\n"
        rep += "Совет: на ТВ откройте Настройки → Аккаунты и вход → ваш аккаунт → «Только приложения».\nРекомендации и реклама исчезнут с главного экрана, Google Play останется."
        if openBro { rep += "\n\nНа ТВ открыта страница TV Bro — нажмите «Установить»." }
        setStatus("Готово: удалено \(removed), отключено \(disabledN).", .green)
        alert(rep)
    }

    // ---------------------------------------------------------------- восстановление
    func restore() async {
        guard target != nil else { alert("Сначала подключитесь к телевизору (шаг 1)."); return }
        guard ask("Вернуть все приложения, которые эта программа умеет удалять, и обычную скорость анимаций?") else { return }
        guard await ensureConnected() else { alert("Нет связи с ТВ. Подключитесь заново."); return }
        await readPackages()
        var all = Set(kGroups.flatMap { $0.pkgs.map { $0.0 } })
        if let files = try? FileManager.default.contentsOfDirectory(atPath: dataDir.path) {
            for f in files where f.hasPrefix("backup_") {
                if let s = try? String(contentsOf: dataDir.appendingPathComponent(f), encoding: .utf8) {
                    for l in s.split(separator: "\n") {
                        let id = l.split(separator: "\t").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
                        if !id.isEmpty { all.insert(id) }
                    }
                }
            }
        }
        let todo = all.filter { !installed.contains($0) || disabled.contains($0) }.sorted()
        var ok = 0, i = 0
        var playOnly: [String] = []
        for p in todo {
            setStatus("Возвращаю \(p)…", .accentColor)
            if disabled.contains(p) {
                if await sh("pm enable \(p)", timeout: 20).out.contains("enabled") { ok += 1 }
            } else {
                if await sh("cmd package install-existing --user 0 \(p)", timeout: 40).out.contains("installed for user") { ok += 1 } else { playOnly.append(p) }
            }
            i += 1
            progress = Double(i) / Double(max(1, todo.count))
        }
        for k in ["window_animation_scale", "transition_animation_scale", "animator_duration_scale"] {
            _ = await sh("settings put global \(k) 1", timeout: 10)
        }
        await readPackages(); fillGroups()
        var msg = "Возвращено: \(ok). Анимации — обычные."
        let known: Set<String> = ["com.netflix.ninja", "com.spotify.tv.android", "com.megogo.application", "com.tvp.vodtv.tv", "pl.tvn.player.tv", "com.tcl.browser",
                                  "com.mitv.tvhome.atv", "com.mitv.tvhome.mitvplus", "com.mitv.tvhome.michannel", "com.mitv.tvhome.oemtab", "com.xiaomi.mitv.tvmanager"]
        let play = playOnly.filter { known.contains($0) }
        if !play.isEmpty { msg += "\n\nЕсли эти приложения были на ТВ, их нужно установить из Google Play:\n" + play.joined(separator: "\n") }
        setStatus("Восстановление завершено.", .green)
        alert(msg)
    }

    func reboot() async {
        guard target != nil else { alert("Сначала подключитесь к телевизору."); return }
        guard ask("Перезагрузить телевизор?\n\nПосле перезагрузки «Беспроводная отладка» обычно выключается, а порт меняется — для нового подключения включите её снова на ТВ.") else { return }
        _ = await adb(["reboot"], timeout: 15)
        target = nil
        setPill("не подключено", .secondary)
        setStatus("ТВ перезагружается. Для нового подключения снова включите отладку на ТВ.", .orange)
    }

    func disconnectSync() {
        guard let t = target, FileManager.default.isExecutableFile(atPath: adbPath) else { return }
        _ = runProcess(adbPath, ["disconnect", t], timeout: 3)
    }
}

// MARK: - Интерфейс

struct CardView<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 14, weight: .semibold))
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
    }
}

struct Field: View {
    let caption: String
    @Binding var text: String
    let width: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption).font(.caption).foregroundColor(.secondary)
            TextField("", text: $text).textFieldStyle(.roundedBorder).frame(width: width)
        }
    }
}

@MainActor
struct ContentView: View {
    @EnvironmentObject var m: Model

    var body: some View {
        VStack(spacing: 14) {
            header
            connCard
            listCard
            actionsCard
        }
        .padding(20)
        .frame(minWidth: 760, minHeight: 700)
        .sheet(isPresented: $m.showHelp) { HelpView(dataDir: m.dataDir.path) { m.showHelp = false } }
    }

    var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TV Cleaner").font(.system(size: 24, weight: .semibold))
                Text("Очистка Google TV на Xiaomi TV A Pro — без рекламы, лишних сервисов и тормозов")
                    .font(.callout).foregroundColor(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                Button("Пошаговая помощь") { m.showHelp = true }
                HStack(spacing: 6) {
                    Circle().fill(m.pillColor).frame(width: 8, height: 8)
                    Text(m.pillText).font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }

    var connCard: some View {
        CardView("1   Подключение к телевизору") {
            HStack(alignment: .bottom, spacing: 12) {
                Field(caption: "IP телевизора", text: $m.ip, width: 150)
                Field(caption: "Порт подключения", text: $m.port, width: 110)
                Field(caption: "Порт сопряжения", text: $m.pairPort, width: 110)
                Field(caption: "Код", text: $m.code, width: 90)
            }
            HStack(spacing: 8) {
                Button("Найти") { m.run { await m.findTv() } }
                Button("Сопряжение") { m.run { await m.pairTv() } }
                Button("Подключить") { m.run { await m.connectAndScan() } }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .disabled(m.busy)
            Text("Сопряжение — только при первом подключении этого Mac. Порты и код — на ТВ: Для разработчиков → Беспроводная отладка.")
                .font(.caption).foregroundColor(.secondary)
            Text(m.status).foregroundColor(m.statusColor).fixedSize(horizontal: false, vertical: true)
        }
    }

    var listCard: some View {
        CardView("2   Что удалить") {
            if m.groups.isEmpty {
                Text("Список появится после подключения. Показываются только приложения, которые реально есть на этом ТВ.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(m.groups) { g in
                            DisclosureGroup(isExpanded: Binding(get: { m.expanded.contains(g.id) },
                                                                set: { v in if v { m.expanded.insert(g.id) } else { m.expanded.remove(g.id) } })) {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(g.items) { it in
                                        Toggle(isOn: m.itemBinding(it.id)) {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(it.label)
                                                Text(it.note).font(.caption).foregroundColor(.secondary)
                                            }
                                        }
                                        .toggleStyle(.checkbox)
                                    }
                                }
                                .padding(.leading, 22).padding(.top, 4)
                            } label: {
                                Toggle(isOn: m.groupBinding(g)) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(g.name)   \(g.items.count)").fontWeight(.semibold)
                                        Text(g.desc).font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                    .padding(.trailing, 8)
                }
                .disabled(m.busy)
            }
        }
        .frame(maxHeight: .infinity)
    }

    var actionsCard: some View {
        CardView("3   Действия") {
            HStack(spacing: 24) {
                Toggle("Ускорить анимации в 2 раза", isOn: $m.anim).toggleStyle(.checkbox)
                Toggle("Открыть на ТВ браузер TV Bro в Google Play", isOn: $m.bro).toggleStyle(.checkbox)
            }
            HStack(spacing: 8) {
                Button("Журнал и резервные копии") { NSWorkspace.shared.open(m.dataDir) }
                    .buttonStyle(.link).font(.caption)
                Spacer()
                Group {
                    Button("Перезагрузить ТВ") { m.run { await m.reboot() } }
                    Button("Вернуть всё") { m.run { await m.restore() } }
                    Button("Очистить") { m.run { await m.clean() } }
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
                .disabled(m.busy)
            }
            ProgressView(value: m.progress).progressViewStyle(.linear).opacity(m.busy ? 1 : 0)
        }
    }
}

@MainActor
struct HelpView: View {
    let dataDir: String
    let onClose: () -> Void
    @State private var idx = 0

    var steps: [(String, String)] {
        return [
            ("Что делает эта программа",
             "TV Cleaner по Wi-Fi удаляет с телевизора рекламу и сервисы Xiaomi, телеметрию и лишние приложения. Из-за них Google TV тормозит.\n\nГлавный экран, Google Play, YouTube, Chromecast, голосовой поиск, пульт и настройки программа не трогает никогда.\n\nВсё удалённое возвращается одной кнопкой «Вернуть всё».\n\nПонадобятся: телевизор, пульт и этот Mac в одной сети Wi-Fi. Займёт минут 10."),
            ("Разрешите доступ к локальной сети",
             "Чтобы найти телевизор, программе нужен доступ к домашней сети.\n\nКогда macOS спросит «Разрешить приложению TV Cleaner искать устройства в локальной сети?», нажмите «Разрешить».\n\nЕсли случайно нажали «Не разрешать»: Системные настройки → Конфиденциальность и безопасность → Локальная сеть → включите TV Cleaner, затем перезапустите программу."),
            ("Включите режим разработчика на ТВ",
             "1. На пульте откройте Настройки (значок шестерёнки).\n2. Система → Сведения.\n3. Найдите строку «Сборка Android TV OS» и нажмите на неё 7 раз подряд.\n\nПоявится надпись «Вы стали разработчиком». Это безопасно: просто открывается скрытое меню настроек."),
            ("Включите беспроводную отладку",
             "1. Вернитесь в Настройки → Система → Для разработчиков.\n2. Включите «Отладка по USB».\n3. Включите «Беспроводная отладка» и подтвердите.\n\nВажно: Mac должен быть в той же Wi-Fi-сети, что и ТВ. Гостевая сеть не подойдёт, VPN лучше выключить.\n\nПосле перезагрузки ТВ беспроводная отладка часто выключается сама. Тогда включите её снова."),
            ("Узнайте адрес телевизора",
             "Откройте пункт «Беспроводная отладка» (нажмите на само название).\n\nВверху написано «IP-адрес и порт», например 192.168.0.87:44425.\n• 192.168.0.87 впишите в поле «IP телевизора»;\n• 44425 впишите в поле «Порт подключения».\n\nМожно сначала нажать «Найти»: программа попробует найти ТВ сама. Если не нашла, впишите вручную."),
            ("Сопряжение (только в первый раз)",
             "Это нужно один раз для каждого компьютера.\n\n1. На ТВ в «Беспроводной отладке» выберите «Сопряжение устройства с кодом».\n2. Появятся 6-значный код и ещё один адрес, например 192.168.0.87:37115.\n3. В программе впишите 37115 в «Порт сопряжения», код — в поле «Код».\n4. Нажмите «Сопряжение».\n\nПорт сопряжения и порт подключения — разные числа. Код действует недолго: если не прошло, откройте окно с кодом заново."),
            ("Подключение",
             "1. Нажмите «Подключить».\n2. На экране ТВ появится «Разрешить отладку?». Отметьте «Всегда разрешать с этого компьютера» и нажмите ОК.\n\nСправа вверху загорится зелёное «подключено», и в разделе «Что удалить» появится список.\n\nНе подключается? Проверьте, что ТВ не в режиме ожидания, отладка включена и порт тот, что сейчас на экране ТВ."),
            ("Выберите, что удалить",
             "Безопасные группы уже отмечены: реклама и телеметрия Xiaomi, лишнее от Google, Prime Video.\n\nОстальное отмечайте, только если точно не пользуетесь:\n• Медиа Xiaomi — без него не откроются флешки;\n• Тюнеры — без них не будет эфирного ТВ с антенны;\n• AirPlay — трансляция с iPhone и Mac на ТВ;\n• Предустановленные приложения — Netflix, Spotify и другие."),
            ("Очистка",
             "1. Нажмите «Очистить» и подтвердите.\n2. Дождитесь конца полоски, обычно это меньше минуты.\n3. Программа покажет, сколько удалено и сколько освободилось памяти.\n\nЕсли связь пропадёт посередине, ничего страшного: подключитесь заново и снова нажмите «Очистить». Уже удалённое программа пропустит.\n\nЖелательно перезагрузить ТВ (кнопка «Перезагрузить ТВ»)."),
            ("Последний штрих на телевизоре",
             "Пультом откройте Настройки → Аккаунты и вход → ваш аккаунт Google → включите «Только приложения».\n\nС главного экрана исчезнут рекомендации и реклама, останутся только ваши приложения. Google Play продолжит работать.\n\nЕсли отмечали TV Bro, на ТВ откроется его страница в Google Play: нажмите «Установить»."),
            ("Если что-то пошло не так",
             "• Пропало нужное приложение: подключитесь и нажмите «Вернуть всё», или установите его из Google Play.\n\n• Не подключается после перезагрузки ТВ: снова включите «Беспроводную отладку», порт будет новый.\n\n• Чёрный экран или не открываются настройки: кнопка микрофона на пульте → «Открой настройки».\n\n• Ничего не помогает: сброс к заводским. Выньте вилку на 10 секунд, зажмите на пульте OK + Назад, вставьте вилку и держите до появления меню → Wipe data / Factory reset.\n\nЖурнал работы: \(dataDir)"),
        ]
    }

    var body: some View {
        let s = steps
        VStack(alignment: .leading, spacing: 0) {
            Text("ШАГ \(idx + 1) ИЗ \(s.count)").font(.caption).foregroundColor(.accentColor).padding(.bottom, 6)
            Text(s[idx].0).font(.system(size: 22, weight: .semibold)).padding(.bottom, 16)
            Text(s[idx].1).font(.body).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 16)
            Divider().padding(.bottom, 14)
            HStack {
                HStack(spacing: 8) {
                    ForEach(0..<s.count, id: \.self) { i in
                        Capsule()
                            .fill(i == idx ? Color.accentColor : (i < idx ? Color.accentColor.opacity(0.35) : Color(nsColor: .separatorColor)))
                            .frame(width: i == idx ? 22 : 8, height: 8)
                    }
                }
                Spacer()
                if idx > 0 { Button("Назад") { idx -= 1 } }
                Button(idx == s.count - 1 ? "Готово" : "Далее") {
                    if idx < s.count - 1 { idx += 1 } else { onClose() }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(32)
        .frame(width: 620, height: 520)
    }
}

// MARK: - Приложение

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: Model?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { return true }
    func applicationWillTerminate(_ notification: Notification) { model?.disconnectSync() }
}

@main
@MainActor
struct TVCleanerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = Model()

    var body: some Scene {
        WindowGroup("TV Cleaner") {
            ContentView()
                .environmentObject(model)
                .onAppear { delegate.model = model }
        }
    }
}
