import XCTest
@testable import BatteryCore

final class BatteryCoreTests: XCTestCase {
    let chrome = AppIdentity(executablePath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
    let node = AppIdentity(executablePath: "/usr/local/bin/node")

    func reading(_ pid: Int32, _ start: UInt64, _ app: AppIdentity, _ joules: Double) -> ProcessReading {
        ProcessReading(process: process(pid, start, app), joules: joules)
    }

    func process(_ pid: Int32, _ start: UInt64, _ app: AppIdentity, _ role: String = "x") -> ProcessIdentity {
        ProcessIdentity(key: ProcessKey(pid: pid, startTicks: start), app: app, role: ProcessRole(role))
    }

    /// Her uygulama için tek süreç: chrome=1, node=2. `alive` varsayılan olarak ikisi de.
    func delta(_ seconds: Double, _ joules: [AppIdentity: Double], alive: Set<Int32> = [1, 2]) -> EnergyDelta {
        EnergyDelta(
            seconds: seconds,
            joules: Dictionary(uniqueKeysWithValues: joules.map { (process($0.key == chrome ? 1 : 2, 0, $0.key), $0.value) }),
            alive: Set(alive.map { ProcessKey(pid: $0, startTicks: 0) })
        )
    }

    func byApp(_ amounts: [ProcessIdentity: Double]) -> [AppIdentity: Double] {
        amounts.reduce(into: [:]) { $0[$1.key.app, default: 0] += $1.value }
    }

    // MARK: Uygulama eşleme

    func testHelperBelongsToOutermostApp() {
        let helper = AppIdentity(executablePath: "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper")
        XCTAssertEqual(helper, chrome)
        XCTAssertEqual(helper.fallbackName, "Google Chrome")
    }

    func testPlainExecutable() {
        XCTAssertFalse(node.isBundle)
        XCTAssertEqual(node.fallbackName, "node")
        XCTAssertFalse(AppIdentity(executablePath: "/opt/my.apple/tool").isBundle)
    }

    // MARK: Enerji farkı (1 tick = 1 ms)

    func testFirstUpdateHasNoDelta() {
        var meter = EnergyMeter()
        XCTAssertNil(meter.update([reading(1, 0, chrome, 500)], nowTicks: 1000, secondsPerTick: 0.001))
    }

    func testSumsProcessesOfSameApp() {
        var meter = EnergyMeter()
        _ = meter.update([reading(1, 0, chrome, 100), reading(2, 0, chrome, 50), reading(3, 0, node, 7)], nowTicks: 1000, secondsPerTick: 0.001)
        let d = meter.update([reading(1, 0, chrome, 104), reading(2, 0, chrome, 52), reading(3, 0, node, 7)], nowTicks: 3000, secondsPerTick: 0.001)!
        XCTAssertEqual(d.seconds, 2, accuracy: 1e-9)
        XCTAssertEqual(byApp(d.joules), [chrome: 6])
    }

    func testNewProcessCountsButLateReadableOneDoesNot() {
        var meter = EnergyMeter()
        _ = meter.update([], nowTicks: 1000, secondsPerTick: 0.001)
        let d = meter.update([reading(1, 1500, chrome, 2), reading(2, 10, node, 9000)], nowTicks: 2000, secondsPerTick: 0.001)
        XCTAssertEqual(byApp(d!.joules), [chrome: 2])
    }

    func testReusedPidDoesNotInheritOldCounter() {
        var meter = EnergyMeter()
        _ = meter.update([reading(1, 0, chrome, 100)], nowTicks: 1000, secondsPerTick: 0.001)
        let d = meter.update([reading(1, 1200, node, 1)], nowTicks: 2000, secondsPerTick: 0.001)
        XCTAssertEqual(byApp(d!.joules), [node: 1])
    }

    func testTooShortIntervalIsNotLost() {
        var meter = EnergyMeter()
        _ = meter.update([reading(1, 0, chrome, 0)], nowTicks: 0, secondsPerTick: 0.001)
        XCTAssertNil(meter.update([reading(1, 0, chrome, 5)], nowTicks: 10, secondsPerTick: 0.001))
        let d = meter.update([reading(1, 0, chrome, 5)], nowTicks: 1000, secondsPerTick: 0.001)
        XCTAssertEqual(byApp(d!.joules), [chrome: 5])
    }

    // MARK: Pencere ortalaması

    func testAverageCoversExactlyTheWindow() {
        var history = PowerHistory(capacity: 300)
        XCTAssertNil(history.average(over: 30))
        history.add(delta(10, [node: 1000]), systemWatts: 50) // 5 sn'si pencerede
        history.add(delta(20, [chrome: 60]), systemWatts: 8)
        history.add(delta(5, [chrome: 30]), systemWatts: nil)
        let a = history.average(over: 30)!
        XCTAssertEqual(byApp(a.watts)[chrome]!, 3, accuracy: 1e-9)
        XCTAssertEqual(byApp(a.watts)[node]!, 500.0 / 30, accuracy: 1e-9)
        XCTAssertEqual(a.systemWatts!, (50.0 * 5 + 8 * 20) / 25, accuracy: 1e-9)
    }

    func testAverageWithShortHistoryUsesWhatExists() {
        var history = PowerHistory(capacity: 300)
        history.add(delta(2, [chrome: 6]), systemWatts: nil)
        let a = history.average(over: 30)!
        XCTAssertEqual(byApp(a.watts)[chrome]!, 3, accuracy: 1e-9)
        XCTAssertNil(a.systemWatts)
    }

    func testHistoryDropsOldEntriesButKeepsCapacity() {
        var history = PowerHistory(capacity: 30)
        history.add(delta(10, [node: 10]), systemWatts: nil)
        for _ in 0..<3 { history.add(delta(10, [chrome: 10]), systemWatts: nil) }
        XCTAssertEqual(byApp(history.average(over: 1000)!.watts), [chrome: 1])
    }

    // MARK: Şarjdan çıkış dönemi

    func battery(ac: Bool, percent: Int) -> BatteryReading {
        BatteryReading(properties: ["ExternalConnected": ac, "CurrentCapacity": percent, "MaxCapacity": 100,
                                    "Voltage": 10000, "Amperage": ac ? 2000 : -1000])
    }

    func testSessionAccumulatesFromUnplugAndFreezesOnPlug() {
        var t = BatterySessionTracker()
        let t0 = Date(timeIntervalSince1970: 0)
        let hour = delta(3600, [chrome: 7200])
        t.record(hour, battery: battery(ac: true, percent: 90), now: t0)
        XCTAssertNil(t.session)
        t.record(hour, battery: battery(ac: false, percent: 90), now: t0 + 10) // karışık aralık sayılmaz
        XCTAssertTrue(t.session!.startedByUnplugging)
        XCTAssertTrue(t.session!.wattHours.isEmpty)
        t.record(hour, battery: battery(ac: false, percent: 80), now: t0 + 20)
        t.record(nil, battery: battery(ac: false, percent: 80), now: t0 + 21)
        t.record(hour, battery: battery(ac: false, percent: 70), now: t0 + 30)
        t.record(hour, battery: battery(ac: true, percent: 70), now: t0 + 40)
        t.record(hour, battery: battery(ac: true, percent: 75), now: t0 + 50)
        let s = t.session!
        XCTAssertEqual(byApp(s.wattHours)[chrome]!, 4, accuracy: 1e-9)
        XCTAssertEqual(s.systemWattHours!, 20, accuracy: 1e-9)
        XCTAssertEqual([s.startPercent, s.lastPercent], [90, 70])
        XCTAssertEqual(s.endedAt, t0 + 40)
        t.record(hour, battery: battery(ac: false, percent: 100), now: t0 + 60)
        XCTAssertEqual(t.session!.startedAt, t0 + 60)
        XCTAssertNil(t.session!.endedAt)
        XCTAssertTrue(t.session!.wattHours.isEmpty)
    }

    func testSessionWhenLaunchedOnBatteryAndUnseenRecharge() {
        var t = BatterySessionTracker()
        let t0 = Date(timeIntervalSince1970: 0)
        t.record(nil, battery: battery(ac: false, percent: 50), now: t0)
        XCTAssertFalse(t.session!.startedByUnplugging)
        t.record(nil, battery: battery(ac: false, percent: 51), now: t0 + 1)
        XCTAssertEqual(t.session!.startedAt, t0)
        t.record(nil, battery: battery(ac: false, percent: 95), now: t0 + 2)
        XCTAssertEqual(t.session!.startedAt, t0 + 2)
        XCTAssertTrue(t.session!.startedByUnplugging)
    }

    // MARK: Pil

    func testDischargingAppleSilicon() {
        let b = BatteryReading(properties: [
            "CurrentCapacity": 72, "MaxCapacity": 100, "AppleRawMaxCapacity": 4500, "Voltage": 12000,
            "InstantAmperage": UInt64(bitPattern: -700), "ExternalConnected": false, "IsCharging": false,
            "TimeRemaining": 312, "PowerTelemetryData": ["SystemLoad": 5000],
        ])
        XCTAssertEqual(b.percent, 72)
        XCTAssertEqual(b.systemWatts!, 8.4, accuracy: 1e-9)
        XCTAssertEqual(b.capacityWh!, 54, accuracy: 1e-9)
        XCTAssertEqual(b.minutesRemaining, 312)
    }

    func testOnACUsesTelemetryNotChargeCurrent() {
        var p: [String: Any] = ["Voltage": 12000, "InstantAmperage": 3000, "ExternalConnected": true,
                                "TimeRemaining": 65535, "PowerTelemetryData": ["SystemLoad": 9500]]
        let b = BatteryReading(properties: p)
        XCTAssertEqual(b.systemWatts!, 9.5, accuracy: 1e-9)
        XCTAssertNil(b.minutesRemaining)
        p["PowerTelemetryData"] = nil
        XCTAssertNil(BatteryReading(properties: p).systemWatts)
    }

    // MARK: Sıralama ve biçim

    func testRankingSplitsTotal() {
        let amounts = [process(1, 0, chrome): 3.0, process(2, 0, node): 1]
        let r = Ranking(amounts, alive: [], total: 10, limit: 1)
        XCTAssertEqual(r.items.map(\.app), [chrome])
        XCTAssertEqual(r.others, 1, accuracy: 1e-9)
        XCTAssertEqual(r.hardware!, 6, accuracy: 1e-9)
        XCTAssertEqual(Ranking(amounts, alive: [], total: nil, limit: 10).items.map(\.app), [chrome, node])
    }

    func testRankingListsLiveProcessesAndMergesClosedOnes() {
        let page = process(10, 5, chrome, "sayfa"), gpu = process(11, 5, chrome, "gpu")
        let r = Ranking(
            [page: 4, gpu: 1, process(12, 5, chrome, "sayfa"): 1, process(13, 5, chrome, "sayfa"): 1],
            alive: [page.key, gpu.key], total: nil, limit: 10
        )
        XCTAssertEqual(r.items.count, 1)
        XCTAssertEqual(r.items[0].amount, 7, accuracy: 1e-9)
        XCTAssertEqual(r.items[0].parts.map(\.pid), [10, nil, 11])
        XCTAssertEqual(r.items[0].parts.map(\.amount), [4, 2, 1])
        XCTAssertEqual(Set(r.items[0].parts.map(\.id)).count, 3)
    }

    func testSessionFoldsClosedProcessesWithoutLosingEnergy() {
        var t = BatterySessionTracker()
        let now = Date(timeIntervalSince1970: 0)
        t.record(nil, battery: battery(ac: false, percent: 90), now: now)
        t.record(delta(1, [chrome: 3600, node: 3600]), battery: battery(ac: false, percent: 90), now: now)
        t.record(delta(1, [node: 3600], alive: [2]), battery: battery(ac: false, percent: 90), now: now)
        t.record(delta(1, [:], alive: [2]), battery: battery(ac: false, percent: 90), now: now)
        XCTAssertEqual(t.session!.wattHours, [process(1, 0, chrome).closed: 1, process(2, 0, node): 2])
    }

    // MARK: Süreç görevleri

    func testRoles() {
        func role(_ path: String, _ app: AppIdentity, _ arguments: [String] = []) -> ProcessRole {
            ProcessRole(executablePath: path, app: app, arguments: arguments)
        }
        let helper = chrome.id + "/Contents/Frameworks/F/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"
        XCTAssertEqual(role(chrome.id + "/Contents/MacOS/Google Chrome", chrome).name, "Ana süreç")
        XCTAssertEqual(role(helper, chrome, ["x", "--type=renderer", "--lang=tr"]), ProcessRole("Web sayfası", isWebPage: true))
        XCTAssertEqual(role(helper, chrome, ["x", "--type=renderer", "--extension-process"]).name, "Uzantı")
        XCTAssertEqual(role(helper, chrome, ["x", "--type=gpu-process"]).name, "GPU işlemleri")
        XCTAssertEqual(role(helper, chrome, ["x", "--type=utility", "--utility-sub-type=network.mojom.NetworkService"]).name, "Ağ")
        XCTAssertEqual(role(helper, chrome, ["x", "--type=utility", "--utility-sub-type=a.mojom.Foo"]).name, "Foo")
        XCTAssertEqual(role(helper, chrome).name, "Google Chrome Helper")
        let safari = AppIdentity(executablePath: "/Applications/Safari.app/Contents/MacOS/Safari")
        XCTAssertTrue(role("/S/com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent", safari).isWebPage)
        XCTAssertEqual(role("/bin/zsh", safari).name, "zsh")
    }

    func testArgumentParsing() {
        let bytes: [UInt8] = [2, 0, 0, 0] + Array("/bin/x\0\0\0\0x\0--type=renderer\0PATH=/bin\0".utf8)
        XCTAssertEqual(ProcessArguments.parse(bytes), ["x", "--type=renderer"])
        XCTAssertEqual(ProcessArguments.parse([]), [])
        XCTAssertEqual(ProcessArguments.parse([9, 0, 0, 0] + Array("/bin/x".utf8)), [])
    }

    // MARK: Görev Yöneticisi (satırlar gerçek Chromium penceresinden)

    let taskRows = [
        ["Görev sütunu sıralanmadı", "Bellek", "CPU", "Ağ", "İşlem kimliği sütunu sıralanmadı"],
        ["Araç: Araç Çubuğu", "44.656K", "0,0", "0", "30644"],
        ["Araç: Çok amaçlı adres çubuğu", "", "", "", ""],
        ["Sekme: Kedi Videosu", "22.140K", "0,0", "0", "30666"],
        ["Sekme: Ana: Sayfa", "23.384K", "0,0", "0", "30665"],
        ["Sekme: Açılan Sayfa", "", "", "", ""],
    ]

    func testTaskManagerTitles() {
        let titles = TaskManagerTable.titles(rows: taskRows, known: [30644, 30665, 30666, 1])
        XCTAssertEqual(titles, [
            30644: ["Araç: Araç Çubuğu", "Araç: Çok amaçlı adres çubuğu"],
            30666: ["Sekme: Kedi Videosu"],
            30665: ["Sekme: Ana: Sayfa", "Sekme: Açılan Sayfa"],
        ])
        XCTAssertEqual(TaskManagerTable.withoutPrefix("Sekme: Ana: Sayfa"), "Ana: Sayfa")
        XCTAssertEqual(TaskManagerTable.withoutPrefix("GPU İşlemi"), "GPU İşlemi")
        XCTAssertEqual(TaskManagerTable.withoutPrefix("Sekme: "), "Sekme: ")
    }

    func testTaskManagerWithoutPidColumn() {
        XCTAssertEqual(TaskManagerTable.titles(rows: taskRows.map { Array($0.prefix(4)) }, known: [30665]), [:])
        XCTAssertEqual(TaskManagerTable.titles(rows: [], known: [1]), [:])
    }

    func testFormat() {
        XCTAssertEqual(Format.watts(8.44), "8,4 W")
        XCTAssertEqual(Format.watts(0.01), "<0,1 W")
        XCTAssertEqual(Format.wattHours(0), "0,0 Wh")
        XCTAssertEqual(Format.percent(4.25), "%4,2")
        XCTAssertEqual(Format.percent(0.01), "<%0,1")
        XCTAssertEqual(Format.duration(minutes: 312), "5 sa 12 dk")
        XCTAssertEqual(Format.interval(seconds: 30), "30 sn")
        XCTAssertEqual(Format.interval(seconds: 120), "2 dk")
        let utc = TimeZone(identifier: "UTC")!, t = Date(timeIntervalSince1970: 14 * 3600 + 300)
        XCTAssertEqual(Format.clock(t, now: t + 60, timeZone: utc), "14:05")
        XCTAssertEqual(Format.clock(t, now: t + 86400, timeZone: utc), "1 Oca 14:05")
    }
}
