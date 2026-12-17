import Foundation
import CoreBluetooth
import UserNotifications

class BLEManager: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate, UNUserNotificationCenterDelegate {
    @Published var status: String = "待机：请点击开始监听"
    @Published var hint: String = "点击下方按钮开始连接钥匙扣"

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var txChar: CBCharacteristic?
    private var rxChar: CBCharacteristic?
    private var scanning = false
    private var connected = false
    private var userDisconnected = false
    private var lastAlertTime: TimeInterval = 0

    let SERVICE_UUID = CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
    let TX_UUID = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")
    let RX_UUID = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        let options: [String: Any] = [
            CBCentralManagerOptionRestoreIdentifierKey: "com.example.keychainalert.central",
            CBCentralManagerOptionShowPowerAlertKey: true
        ]
        central = CBCentralManager(delegate: self, queue: nil, options: options)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge, .criticalAlert]) { _, _ in }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOff:
            DispatchQueue.main.async { self.status = "请先打开手机蓝牙" }
        case .unauthorized:
            DispatchQueue.main.async { self.status = "蓝牙权限被拒绝，请到设置中开启" }
        default:
            break
        }
    }

    func startListening() {
        userDisconnected = false
        if connected {
            DispatchQueue.main.async { self.status = "监听中：等待钥匙掉落..." }
            return
        }
        startScan()
    }

    func sendAck() {
        guard let p = peripheral, let rx = rxChar, connected else {
            DispatchQueue.main.async { self.status = "❌ 未连接，ACK 发送失败" }
            return
        }
        let data = "ACK".data(using: .utf8)!
        p.writeValue(data, for: rx, type: .withResponse)
        DispatchQueue.main.async { self.status = "正在发送 ACK..." }
    }

    func disconnectUser() {
        userDisconnected = true
        stopScan()
        connected = false
        txChar = nil
        rxChar = nil
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        peripheral = nil
        DispatchQueue.main.async { self.status = "已手动断开（待机）" }
    }

    private func startScan() {
        guard central.state == .poweredOn, !scanning, !userDisconnected else { return }
        scanning = true
        DispatchQueue.main.async { self.status = "正在扫描 KeychainDropAlert..." }
        central.scanForPeripherals(withServices: [SERVICE_UUID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    private func stopScan() {
        guard scanning else { return }
        central.stopScan()
        scanning = false
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
        DispatchQueue.main.async { self.status = "找到设备，正在连接..." }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connected = true
        userDisconnected = false
        DispatchQueue.main.async { self.status = "已连接，正在发现服务..." }
        peripheral.discoverServices([SERVICE_UUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connected = false
        txChar = nil
        rxChar = nil
        self.peripheral = nil
        if userDisconnected {
            DispatchQueue.main.async { self.status = "已手动断开（待机）" }
        } else {
            DispatchQueue.main.async { self.status = "连接断开，重新扫描..." }
            startScan()
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String : Any]) {
        if let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] {
            for p in peripherals {
                self.peripheral = p
                p.delegate = self
                if p.state == .connected {
                    p.discoverServices([SERVICE_UUID])
                } else {
                    central.connect(p, options: nil)
                }
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { DispatchQueue.main.async { self.status = "发现服务失败" }; return }
        guard let service = peripheral.services?.first(where: { $0.uuid == SERVICE_UUID }) else {
            DispatchQueue.main.async { self.status = "未找到目标服务" }; return
        }
        peripheral.discoverCharacteristics([TX_UUID, RX_UUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else { return }
        for char in service.characteristics ?? [] {
            if char.uuid == TX_UUID {
                txChar = char
                peripheral.setNotifyValue(true, for: char)
            } else if char.uuid == RX_UUID {
                rxChar = char
            }
        }
        DispatchQueue.main.async { self.status = "监听中：等待钥匙掉落..." }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let text = String(data: data, encoding: .utf8) ?? ""
        if text.contains("FALL DETECTED") {
            let now = Date().timeIntervalSince1970
            if now - lastAlertTime < 0.8 { return }
            lastAlertTime = now
            DispatchQueue.main.async { self.status = "检测到掉落！点击通知“我已找到”发送 ACK" }
            scheduleFallNotification()
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self] in
                guard let self = self else { return }
                if self.connected { self.status = "监听中：等待钥匙掉落..." }
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if error == nil {
            DispatchQueue.main.async { self.status = "已发送 ACK，蜂鸣器应已停止" }
        } else {
            DispatchQueue.main.async { self.status = "ACK 发送失败" }
        }
    }

    private func scheduleFallNotification() {
        let content = UNMutableNotificationContent()
        content.title = "掉落提醒！"
        content.body = "检测到钥匙掉落，点击确认已找到"
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            if settings.criticalAlertSetting == .enabled {
                content.interruptionLevel = .critical
                content.sound = UNNotificationSound.criticalSoundNamed(UNNotificationSoundName("fall_alert.wav"), withAudioVolume: 1.0)
            }
            let request = UNNotificationRequest(identifier: "fall_alert", content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.notification.request.identifier == "fall_alert" {
            sendAck()
        }
    }
}
