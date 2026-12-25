import CoreMotion
import EventKit
import EventKitUI
import Flutter
import Photos
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, EKEventEditViewDelegate {
  private let eventStore = EKEventStore()
  private let pedometer = CMPedometer()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let controller = window?.rootViewController as? FlutterViewController {
      let appChannel = FlutterMethodChannel(
        name: "com.qingheng.bodylog/app", binaryMessenger: controller.binaryMessenger)
      appChannel.setMethodCallHandler { call, result in
        switch call.method {
        case "getAppVersion":
          result(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
        case "getDocumentsDir":
          result(NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first)
        case "openUrl":
          guard let args = call.arguments as? [String: Any],
                let raw = args["url"] as? String,
                let url = URL(string: raw),
                url.scheme?.lowercased() == "https" else {
            result(false)
            return
          }
          DispatchQueue.main.async {
            UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
          }
        default:
          result(FlutterMethodNotImplemented)
        }
      }

      let activityChannel = FlutterMethodChannel(
        name: "com.qingheng.bodylog/activity", binaryMessenger: controller.binaryMessenger)
      activityChannel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(FlutterMethodNotImplemented)
          return
        }
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "isPedometerAvailable":
          result(CMPedometer.isStepCountingAvailable())
        case "hasActivityPermission":
          if #available(iOS 11.0, *) {
            result(CMPedometer.authorizationStatus() == .authorized)
          } else {
            result(true)
          }
        case "requestActivityPermission":
          self.handleRequestActivityPermission(result: result)
        case "readPedometerDays":
          let days = max(1, min((args["days"] as? Int) ?? 7, 7))
          self.handleReadPedometerDays(days: days, result: result)
        case "setBackgroundStepTracking":
          result(true)
        case "isBackgroundStepTrackingEnabled":
          result(false)
        default:
          result(FlutterMethodNotImplemented)
        }
      }

      let keepChannel = FlutterMethodChannel(
        name: "com.qingheng.bodylog/keep", binaryMessenger: controller.binaryMessenger)
      keepChannel.setMethodCallHandler { call, result in
        switch call.method {
        case "isInstalled":
          result(UIApplication.shared.canOpenURL(URL(string: "keep://")!))
        case "openAuthorization":
          guard let args = call.arguments as? [String: Any],
                let value = args["url"] as? String,
                let url = URL(string: value),
                url.scheme == "keep", url.host == "webview",
                let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
                let decoded = String(parts.percentEncodedPath.dropFirst()).removingPercentEncoding,
                let auth = URLComponents(string: decoded),
                auth.scheme == "https", auth.host == "show.gotokeep.com",
                auth.path == "/login/auth", auth.user == nil, auth.password == nil,
                auth.port == nil, auth.fragment == nil,
                UIApplication.shared.canOpenURL(url) else {
            result(false)
            return
          }
          UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
        default:
          result(FlutterMethodNotImplemented)
        }
      }

      let schedulerChannel = FlutterMethodChannel(
        name: "com.qingheng.bodylog/scheduler", binaryMessenger: controller.binaryMessenger)
      schedulerChannel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(["status": "failed", "error": "App unavailable"])
          return
        }
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "saveImageToGallery":
          self.handleSaveImageToGallery(args: args, result: result)
        case "shareImage":
          self.handleShareImage(args: args, result: result)
        case "shareImages":
          self.handleShareImages(args: args, result: result)
        case "shareTextFile":
          self.handleShareTextFile(args: args, result: result)
        case "addCalendarEvents":
          self.handleAddCalendarEvents(args: args, result: result)
        case "openCalendarInsert":
          self.handleOpenCalendarInsert(args: args, result: result)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func eventEditViewController(
    _ controller: EKEventEditViewController,
    didCompleteWith action: EKEventEditViewAction
  ) {
    controller.dismiss(animated: true, completion: nil)
  }

  private func handleRequestActivityPermission(result: @escaping FlutterResult) {
    guard CMPedometer.isStepCountingAvailable() else {
      result(false)
      return
    }
    let now = Date()
    let start = now.addingTimeInterval(-60)
    pedometer.queryPedometerData(from: start, to: now) { _, error in
      DispatchQueue.main.async {
        if error == nil {
          result(true)
          return
        }
        if #available(iOS 11.0, *) {
          result(CMPedometer.authorizationStatus() == .authorized)
        } else {
          result(false)
        }
      }
    }
  }

  private func handleReadPedometerDays(days: Int, result: @escaping FlutterResult) {
    guard CMPedometer.isStepCountingAvailable() else {
      result([])
      return
    }
    let calendar = Calendar.current
    let now = Date()
    let todayStart = calendar.startOfDay(for: now)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"

    let group = DispatchGroup()
    let lock = NSLock()
    var rows: [[String: Any]] = []

    for offset in 0..<days {
      guard let dayStart = calendar.date(byAdding: .day, value: -offset, to: todayStart) else {
        continue
      }
      let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? now
      let dayEnd = offset == 0 ? now : min(nextDayStart, now)
      let key = formatter.string(from: dayStart)
      group.enter()
      pedometer.queryPedometerData(from: dayStart, to: dayEnd) { data, error in
        defer { group.leave() }
        guard error == nil, let data = data else { return }
        let steps = data.numberOfSteps.intValue
        if steps <= 0 { return }
        var entry: [String: Any] = ["date": key, "steps": steps]
        if let dist = data.distance?.doubleValue, dist > 0 {
          entry["distanceMeters"] = dist
        }
        lock.lock()
        rows.append(entry)
        lock.unlock()
      }
    }

    group.notify(queue: .main) {
      let sorted = rows.sorted { ($0["date"] as? String ?? "") < ($1["date"] as? String ?? "") }
      result(sorted)
    }
  }

  private func sanitizeFileName(_ raw: String, fallback: String) -> String {
    let base = URL(fileURLWithPath: raw).lastPathComponent
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "\\", with: "_")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return base.isEmpty ? fallback : base
  }

  private func topViewController() -> UIViewController? {
    var root = window?.rootViewController
    if root == nil {
      root = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }?.rootViewController
    }
    var current = root
    while let presented = current?.presentedViewController {
      current = presented
    }
    return current
  }

  private func presentActivityController(
    items: [Any],
    subject: String?,
    result: @escaping FlutterResult
  ) {
    DispatchQueue.main.async {
      guard let presenter = self.topViewController() else {
        result(["status": "failed", "error": "No active view controller"])
        return
      }
      let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
      if let subject = subject, !subject.isEmpty {
        activity.setValue(subject, forKey: "subject")
      }
      if let popover = activity.popoverPresentationController {
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(
          x: presenter.view.bounds.midX,
          y: presenter.view.bounds.midY,
          width: 0,
          height: 0
        )
        popover.permittedArrowDirections = []
      }
      presenter.present(activity, animated: true) {
        result(["status": "shared"])
      }
    }
  }

  private func handleSaveImageToGallery(args: [String: Any], result: @escaping FlutterResult) {
    guard let typedData = args["bytes"] as? FlutterStandardTypedData, !typedData.data.isEmpty else {
      result(["status": "failed", "error": "Empty image data"])
      return
    }
    let data = typedData.data
    let rawName = args["fileName"] as? String ?? "poise_chart.png"
    let safeName = sanitizeFileName(rawName, fallback: "poise_chart.png")

    func saveBytes() {
      PHPhotoLibrary.shared().performChanges({
        let creation = PHAssetCreationRequest.forAsset()
        let options = PHAssetResourceCreationOptions()
        options.originalFilename = safeName
        creation.addResource(with: .photo, data: data, options: options)
      }) { success, error in
        DispatchQueue.main.async {
          if success {
            result(["status": "saved"])
          } else {
            result(["status": "failed", "error": error?.localizedDescription ?? "Save failed"])
          }
        }
      }
    }

    let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
    switch status {
    case .authorized, .limited:
      saveBytes()
    case .notDetermined:
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { nextStatus in
        if nextStatus == .authorized || nextStatus == .limited {
          saveBytes()
        } else {
          DispatchQueue.main.async {
            result(["status": "failed", "error": "Photo library permission denied"])
          }
        }
      }
    default:
      result(["status": "failed", "error": "Photo library permission denied"])
    }
  }

  private func handleShareImage(args: [String: Any], result: @escaping FlutterResult) {
    guard let typedData = args["bytes"] as? FlutterStandardTypedData, !typedData.data.isEmpty else {
      result(["status": "failed", "error": "Empty image data"])
      return
    }
    let safeName = sanitizeFileName(args["fileName"] as? String ?? "poise_chart.png", fallback: "poise_chart.png")
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("poise_share_\(UUID().uuidString)", isDirectory: true)
    let fileURL = dir.appendingPathComponent(safeName)
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try typedData.data.write(to: fileURL, options: .atomic)
    } catch {
      result(["status": "failed", "error": error.localizedDescription])
      return
    }
    var items: [Any] = [fileURL]
    if let text = args["text"] as? String, !text.isEmpty {
      items.append(text)
    }
    presentActivityController(items: items, subject: args["title"] as? String, result: result)
  }

  private func handleShareImages(args: [String: Any], result: @escaping FlutterResult) {
    guard let rawImages = args["images"] as? [[String: Any]], !rawImages.isEmpty else {
      result(["status": "failed", "error": "Empty image list"])
      return
    }
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("poise_share_\(UUID().uuidString)", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    } catch {
      result(["status": "failed", "error": error.localizedDescription])
      return
    }
    var urls: [URL] = []
    for (idx, item) in rawImages.enumerated() {
      guard let typedData = item["bytes"] as? FlutterStandardTypedData, !typedData.data.isEmpty else {
        continue
      }
      let safeName = sanitizeFileName(
        item["fileName"] as? String ?? "poise_card_\(idx + 1).png",
        fallback: "poise_card_\(idx + 1).png"
      )
      let fileURL = dir.appendingPathComponent(safeName)
      do {
        try typedData.data.write(to: fileURL, options: .atomic)
        urls.append(fileURL)
      } catch {
        result(["status": "failed", "error": error.localizedDescription])
        return
      }
    }
    if urls.isEmpty {
      result(["status": "failed", "error": "No valid images"])
      return
    }
    var items: [Any] = urls
    if let text = args["text"] as? String, !text.isEmpty {
      items.append(text)
    }
    presentActivityController(items: items, subject: args["title"] as? String, result: result)
  }

  private func handleShareTextFile(args: [String: Any], result: @escaping FlutterResult) {
    guard let content = args["content"] as? String, !content.isEmpty else {
      result(["status": "failed", "error": "Empty file content"])
      return
    }
    let safeName = sanitizeFileName(args["fileName"] as? String ?? "poise_export.csv", fallback: "poise_export.csv")
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("poise_export_\(UUID().uuidString)", isDirectory: true)
    let fileURL = dir.appendingPathComponent(safeName)
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      try content.write(to: fileURL, atomically: true, encoding: .utf8)
    } catch {
      result(["status": "failed", "error": error.localizedDescription])
      return
    }
    presentActivityController(items: [fileURL], subject: args["title"] as? String, result: result)
  }

  private func parseRecurrenceRule(_ raw: String?) -> EKRecurrenceRule? {
    guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
      return nil
    }
    var freq: EKRecurrenceFrequency?
    var daysOfWeek: [EKRecurrenceDayOfWeek]?
    var count: Int?
    let dayMap: [String: EKWeekday] = [
      "MO": .monday,
      "TU": .tuesday,
      "WE": .wednesday,
      "TH": .thursday,
      "FR": .friday,
      "SA": .saturday,
      "SU": .sunday,
    ]
    for part in raw.split(separator: ";") {
      let kv = part.split(separator: "=", maxSplits: 1)
      guard kv.count == 2 else { continue }
      let key = kv[0].uppercased()
      let val = String(kv[1]).uppercased()
      switch key {
      case "FREQ":
        if val == "DAILY" {
          freq = .daily
        } else if val == "WEEKLY" {
          freq = .weekly
        }
      case "BYDAY":
        let parsed = val.split(separator: ",").compactMap { code -> EKRecurrenceDayOfWeek? in
          guard let weekday = dayMap[String(code)] else { return nil }
          return EKRecurrenceDayOfWeek(weekday)
        }
        if !parsed.isEmpty {
          daysOfWeek = parsed
        }
      case "COUNT":
        if let n = Int(val), n > 0 {
          count = n
        }
      default:
        break
      }
    }
    guard let resolvedFreq = freq else { return nil }
    let end = count.map { EKRecurrenceEnd(occurrenceCount: $0) }
    return EKRecurrenceRule(
      recurrenceWith: resolvedFreq,
      interval: 1,
      daysOfTheWeek: daysOfWeek,
      daysOfTheMonth: nil,
      monthsOfTheYear: nil,
      weeksOfTheYear: nil,
      daysOfTheYear: nil,
      setPositions: nil,
      end: end
    )
  }

  private func buildEvent(from map: [String: Any], in store: EKEventStore) -> EKEvent {
    let event = EKEvent(eventStore: store)
    let title = (map["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    event.title = title.isEmpty ? "Poise" : title
    if let desc = map["description"] as? String, !desc.isEmpty {
      event.notes = desc
    }
    let startMillis = (map["startMillis"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970 * 1000
    let startDate = Date(timeIntervalSince1970: startMillis / 1000.0)
    let durationMin = max(5, min(720, (map["durationMinutes"] as? NSNumber)?.intValue ?? 45))
    let endMillis = (map["endMillis"] as? NSNumber)?.doubleValue ?? 0
    let endDate = endMillis > startMillis
      ? Date(timeIntervalSince1970: endMillis / 1000.0)
      : startDate.addingTimeInterval(Double(durationMin * 60))
    event.startDate = startDate
    event.endDate = endDate
    let reminderMin = max(0, min(1440, (map["reminderMinutes"] as? NSNumber)?.intValue ?? 15))
    if reminderMin > 0 {
      event.addAlarm(EKAlarm(relativeOffset: TimeInterval(-reminderMin * 60)))
    }
    if let rule = parseRecurrenceRule(map["rrule"] as? String) {
      event.addRecurrenceRule(rule)
    }
    event.calendar = store.defaultCalendarForNewEvents
    return event
  }

  private func requestCalendarWriteAccess(completion: @escaping (Bool) -> Void) {
    if #available(iOS 17.0, *) {
      eventStore.requestWriteOnlyAccessToEvents { granted, _ in
        DispatchQueue.main.async { completion(granted) }
      }
    } else {
      eventStore.requestAccess(to: .event) { granted, _ in
        DispatchQueue.main.async { completion(granted) }
      }
    }
  }

  private func handleAddCalendarEvents(args: [String: Any], result: @escaping FlutterResult) {
    guard let rawEvents = args["events"] as? [[String: Any]], !rawEvents.isEmpty else {
      result(["status": "failed", "error": "No events provided"])
      return
    }
    requestCalendarWriteAccess { [weak self] granted in
      guard let self = self else {
        result(["status": "failed", "error": "App unavailable"])
        return
      }
      if !granted {
        result(["status": "permission_denied"])
        return
      }
      if self.eventStore.defaultCalendarForNewEvents == nil {
        result(["status": "no_calendar"])
        return
      }
      var added = 0
      var lastError: String?
      for map in rawEvents {
        let ev = self.buildEvent(from: map, in: self.eventStore)
        do {
          try self.eventStore.save(ev, span: .thisEvent, commit: false)
          added += 1
        } catch {
          lastError = error.localizedDescription
        }
      }
      do {
        if added > 0 {
          try self.eventStore.commit()
          result(["status": "added", "addedCount": added])
        } else {
          result(["status": "failed", "error": lastError ?? "Failed to save events"])
        }
      } catch {
        result(["status": "failed", "error": error.localizedDescription])
      }
    }
  }

  private func handleOpenCalendarInsert(args: [String: Any], result: @escaping FlutterResult) {
    DispatchQueue.main.async {
      guard let presenter = self.topViewController() else {
        result(["status": "failed", "error": "No active view controller"])
        return
      }
      let editor = EKEventEditViewController()
      editor.eventStore = self.eventStore
      editor.event = self.buildEvent(from: args, in: self.eventStore)
      editor.editViewDelegate = self
      presenter.present(editor, animated: true) {
        result(["status": "opened_ui"])
      }
    }
  }
}
