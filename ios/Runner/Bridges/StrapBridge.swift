import CoreBluetooth
import Flutter
import UIKit

/// Bluetooth heart rate straps (standard Heart Rate service 0x180D).
final class StrapBridge: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
  private static let shared = StrapBridge()
  private static let service = CBUUID(string: "180D")
  private static let measurement = CBUUID(string: "2A37")

  private var channel: FlutterMethodChannel?
  private var central: CBCentralManager?
  private var waiting: [(CBManagerState) -> Void] = []
  private var wanted: UUID?
  private var strap: CBPeripheral?
  private weak var picker: StrapPicker?

  static func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "gymmane/strap", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in shared.handle(call, result) }
    shared.channel = channel
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "canPair":
      result(true)
    case "available":
      // Touching Bluetooth shows the permission prompt, so don't before it's asked for.
      if CBCentralManager.authorization == .notDetermined {
        result(true)
      } else {
        ready { result($0 == .poweredOn) }
      }
    case "granted":
      result(CBCentralManager.authorization == .allowedAlways)
    case "permission":
      ready { _ in result(CBCentralManager.authorization == .allowedAlways) }
    case "pair":
      ready { state in
        guard state == .poweredOn else {
          result(nil)
          return
        }
        self.pair(result)
      }
    case "forget":
      if let id = call.arguments as? String, wanted?.uuidString == id { stop() }
      result(nil)
    case "start":
      guard let id = (call.arguments as? String).flatMap(UUID.init(uuidString:)) else {
        result(false)
        return
      }
      ready { state in result(state == .poweredOn && self.start(id)) }
    case "stop":
      stop()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func ready(_ then: @escaping (CBManagerState) -> Void) {
    let manager = central ?? CBCentralManager(delegate: self, queue: .main)
    central = manager
    if manager.state == .unknown || manager.state == .resetting {
      waiting.append(then)
    } else {
      then(manager.state)
    }
  }

  private func pair(_ result: @escaping FlutterResult) {
    guard let central = central, picker == nil, let host = Presenter.top() else {
      result(nil)
      return
    }
    let list = StrapPicker { [weak self] chosen in
      self?.central?.stopScan()
      result(chosen.map { ["id": $0.identifier.uuidString, "name": $0.name ?? ""] })
    }
    // A strap already in use by another app is connected and no longer advertises.
    central.retrieveConnectedPeripherals(withServices: [Self.service]).forEach(list.add)
    let sheet = UINavigationController(rootViewController: list)
    sheet.presentationController?.delegate = list
    sheet.sheetPresentationController?.detents = [.medium(), .large()]
    picker = list
    host.present(sheet, animated: true)
    central.scanForPeripherals(withServices: [Self.service])
  }

  private func start(_ id: UUID) -> Bool {
    stop()
    guard let central = central,
          let found = central.retrievePeripherals(withIdentifiers: [id]).first
    else { return false }
    wanted = id
    strap = found
    found.delegate = self
    // Never times out: iOS connects whenever the strap comes in range.
    central.connect(found)
    return true
  }

  private func stop() {
    wanted = nil
    if let old = strap { central?.cancelPeripheralConnection(old) }
    strap = nil
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard central.state != .unknown, central.state != .resetting else { return }
    let calls = waiting
    waiting = []
    calls.forEach { $0(central.state) }
    guard let strap = strap else { return }
    if central.state == .poweredOn {
      central.connect(strap)
    } else {
      channel?.invokeMethod("lost", arguments: nil)
    }
  }

  func centralManager(
    _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any], rssi RSSI: NSNumber
  ) {
    picker?.add(peripheral)
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    if peripheral.identifier == wanted { peripheral.discoverServices([Self.service]) }
  }

  func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
    retry(peripheral)
  }

  func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
    guard peripheral.identifier == wanted else { return }
    channel?.invokeMethod("lost", arguments: nil)
    retry(peripheral)
  }

  private func retry(_ peripheral: CBPeripheral) {
    guard peripheral.identifier == wanted, central?.state == .poweredOn else { return }
    central?.connect(peripheral)
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    peripheral.services?.filter { $0.uuid == Self.service }.forEach {
      peripheral.discoverCharacteristics([Self.measurement], for: $0)
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
    service.characteristics?.filter { $0.uuid == Self.measurement }.forEach {
      peripheral.setNotifyValue(true, for: $0)
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
    guard peripheral.identifier == wanted, characteristic.uuid == Self.measurement,
          let bytes = characteristic.value.map([UInt8].init), bytes.count >= 2
    else { return }
    let wide = bytes[0] & 1 == 1
    if wide && bytes.count < 3 { return }
    let bpm = wide ? Int(bytes[1]) | Int(bytes[2]) << 8 : Int(bytes[1])
    if bpm > 0 { channel?.invokeMethod("bpm", arguments: bpm) }
  }
}

private final class StrapPicker: UITableViewController, UIAdaptivePresentationControllerDelegate {
  private var found: [CBPeripheral] = []
  private var done: ((CBPeripheral?) -> Void)?

  init(done: @escaping (CBPeripheral?) -> Void) {
    self.done = done
    super.init(style: .insetGrouped)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

  override func viewDidLoad() {
    super.viewDidLoad()
    title = "Bluetooth"
    let spinner = UIActivityIndicatorView(style: .medium)
    spinner.startAnimating()
    navigationItem.leftBarButtonItem = UIBarButtonItem(customView: spinner)
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
    tableView.register(UITableViewCell.self, forCellReuseIdentifier: "strap")
  }

  func add(_ peripheral: CBPeripheral) {
    guard !found.contains(where: { $0.identifier == peripheral.identifier }) else { return }
    found.append(peripheral)
    if isViewLoaded { tableView.reloadData() }
  }

  @objc private func cancel() { close(nil) }

  private func close(_ chosen: CBPeripheral?) {
    let answer = done
    done = nil
    dismiss(animated: true)
    answer?(chosen)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    done?(nil)
    done = nil
  }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { found.count }

  override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = tableView.dequeueReusableCell(withIdentifier: "strap", for: indexPath)
    var content = cell.defaultContentConfiguration()
    content.text = found[indexPath.row].name ?? found[indexPath.row].identifier.uuidString
    content.image = UIImage(systemName: "heart.fill")
    cell.contentConfiguration = content
    return cell
  }

  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    close(found[indexPath.row])
  }
}
