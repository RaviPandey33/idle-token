import SwiftUI

@MainActor final class Model: NSObject, ObservableObject {
  static let folder = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Idle Token")
  let file = folder.appendingPathComponent("plan.json")
  @Published var schedules = [Schedule]()
  @Published var plan = Plan()
  @Published var usage: Usage?
  @Published var status = "Connecting to Codex…"
  @Published var busy = false
  @Published var broken = false
  @Published var checkingTime = Date()
  var timer: Timer?, worker: Process?, current: UUID?, deadline = Date(), reason = ""
  var idle: Double {
    [
      CGEventType.mouseMoved, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel,
      .flagsChanged, .leftMouseDragged,
    ].map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min()
      ?? 0
  }
  override init() {
    super.init()
    do {
      try FileManager.default.createDirectory(
        at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let legacy = Self.folder.deletingLastPathComponent().appendingPathComponent(
        "CreditPilot/plan.json")
      if !FileManager.default.fileExists(atPath: file.path),
        FileManager.default.fileExists(atPath: legacy.path)
      {
        try FileManager.default.copyItem(at: legacy, to: file)
      }
      schedules = Schedule.read()
      if FileManager.default.fileExists(atPath: file.path) {
        plan = try JSONDecoder().decode(Plan.self, from: Data(contentsOf: file))
        for i in plan.jobs.indices where plan.jobs[i].state == "Running" {
          plan.pattern?.runStart = nil
          plan.pattern?.runLength = nil
          plan.shortStats?.usage.runStart = nil
          plan.shortStats?.usage.runLength = nil
          plan.pattern?.mixedUntil = Date().addingTimeInterval(300)
          plan.jobs[i].state = "Interrupted"
          plan.jobs[i].weekly = false
        }
        save()
      }
    } catch {
      broken = true
      status = "Cannot open local task data. Automation blocked."
      return
    }
    refresh()
    NotificationCenter.default.addObserver(
      self, selector: #selector(quitting), name: NSApplication.willTerminateNotification,
      object: nil)
    timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.tick() }
    }
  }
  func save() {
    guard !broken else { return }
    do { try JSONEncoder().encode(plan).write(to: file, options: .atomic) } catch {
      broken = true
      plan.enabled = false
      stop("Storage error")
      status = "Cannot save tasks. Automation blocked."
    }
  }
  @objc func quitting() {
    stop("Quit")
    save()
  }
  func tick() {
    let previous = checkingTime
    checkingTime = Date()
    plan.pattern?.activity(from: previous, to: checkingTime, idle: idle)
    plan.insights?.observe(checkingTime, from: previous, idle: idle)
    if checkingTime.timeIntervalSince(previous) > 30 { awakeSince = checkingTime }
    if checkingTime.timeIntervalSince(lastSaved) > 120 {
      save()
      lastSaved = checkingTime
    }
    if worker != nil {
      if let reset = usage?.nextReset, reset <= Date() {
        stop("Reset reached")
      } else if Date() >= deadline {
        stop("Time limit")
      } else if idle < 15 {
        stop("User returned")
      }
    }
    let interval: Double = worker != nil ? 60 : plan.enabled ? 180 : 900
    if let u = usage, u.nextReset <= Date() {
      usage = nil
      refresh()
      return
    }
    if Date().timeIntervalSince(lastCheck) >= interval { refresh() }
  }
  var lastSaved = Date(), awakeSince = Date(), lastTokens = Date.distantPast
  var safeIdle: Double { min(idle, max(0, Date().timeIntervalSince(awakeSince))) }
  var lastCheck = Date.distantPast
  func refresh() {
    guard !busy && !broken else { return }
    busy = true
    lastCheck = Date()
    let wantTokens = Date().timeIntervalSince(lastTokens) > 3600
    if wantTokens { lastTokens = Date() }
    let dir = Self.folder
    Task {
      let result = await Task.detached {
        Result { try Bridge.read(dir, includeTokens: wantTokens) }
      }.value
      busy = false
      switch result {
      case .failure(let error):
        usage = nil
        stop("Usage unavailable")
        if case Issue.message(let msg) = error {
          status = msg
        } else {
          status = "Unable to start Codex."
        }
      case .success(let u):
        if worker != nil, let why = plan.stopReason(u, now: Date()) { stop(why) }
        guard u.nextReset > Date(), !plan.expectsShort || u.short != nil else {
          usage = nil
          status = "Waiting for fresh limits from Codex"
          return
        }
        usage = u
        schedules = Schedule.read()
        if let j = plan.jobs.first(where: { $0.id == current }), !plan.eligible(j, schedules) {
          stop("Schedule changed")
        }
        plan.record(u)
        save()

        guard !broken else { return }
        if worker != nil {
          status = "Working on a draft"
          return
        }
        if !NSRunningApplication.runningApplications(
          withBundleIdentifier: "local.creditpilot.desktop"
        ).isEmpty {
          status = "Quit CreditPilot to allow Idle Token to run tasks"
          return
        }
        let d = plan.decision(u, idleSeconds: safeIdle, schedules: schedules)
        status = d.0
        if let id = d.1 { start(id) }
      }
    }
  }
  func toggle() {
    guard !broken && (plan.enabled || usage != nil) else { return }
    plan.enabled.toggle()
    save()
    if !plan.enabled {
      stop("Paused")
      status = "Automation paused"
    } else {
      status = "Checking usage…"
      refresh()
    }
  }
  func stop(_ msg: String) {
    guard let p = worker, p.isRunning else { return }
    guard reason.isEmpty else { return }
    reason = msg
    p.terminate()
    DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
      if p.isRunning { Darwin.kill(p.processIdentifier, SIGKILL) }
    }
  }
  func start(_ id: UUID) {
    guard let i = plan.jobs.firstIndex(where: { $0.id == id }), worker == nil else { return }
    guard !broken, plan.enabled, let u = usage,
      plan.decision(u, idleSeconds: safeIdle, schedules: schedules).1 == id
    else { return }
    let j = plan.jobs[i]
    let dir = Self.folder.appendingPathComponent(UUID().uuidString)
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
      let p = try Bridge.worker(dir)
      let input = Pipe()
      p.standardInput = input
      p.terminationHandler = { proc in
        let success = proc.terminationStatus == 0
        Task { @MainActor in self.finish(id, dir, success) }
      }
      if let five = u.short {
        plan.shortStats?.usage.runStart = five.left
        plan.shortStats?.usage.runLength = j.minutes
      }
      plan.pattern?.runStart = u.left
      plan.pattern?.runLength = j.minutes
      plan.jobs[i].state = "Running"
      plan.runs += 1
      plan.insights?.current?.attempts = plan.runs
      plan.lastRun = Date()
      save()
      guard !broken else { return }
      reason = ""
      deadline = Date().addingTimeInterval(Double(j.minutes * 60))
      try p.run()
      worker = p
      current = id
      status = "Working on a draft"
      let data = Data(
        ("Write a self-contained draft in Markdown using only the prompt. No tools, files, external actions or invented research. State any limitations.\n\n"
          + j.prompt).utf8)
      DispatchQueue.global().async {
        try? input.fileHandleForWriting.write(contentsOf: data)
        try? input.fileHandleForWriting.close()
      }
    } catch {
      plan.pattern?.runStart = nil
      plan.pattern?.runLength = nil
      plan.shortStats?.usage.runStart = nil
      plan.shortStats?.usage.runLength = nil
      plan.jobs[i].state = "Failed"
      plan.jobs[i].weekly = false
      plan.enabled = false
      status = "Could not launch worker. Automation paused."
      save()
    }
  }
  func finish(_ id: UUID, _ dir: URL, _ success: Bool) {
    guard current == id, let i = plan.jobs.firstIndex(where: { $0.id == id }) else { return }
    plan.pattern?.mixedUntil = Date().addingTimeInterval(300)
    plan.shortStats?.usage.mixedUntil = Date().addingTimeInterval(300)
    worker = nil
    current = nil
    let output = dir.appendingPathComponent("answer.md")
    let draft = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
    let ok = success && !draft.isEmpty && reason.isEmpty
    plan.jobs[i].state = ok ? "Done" : reason.isEmpty ? "Failed" : reason
    if !ok && reason.isEmpty { plan.enabled = false }
    if !ok { plan.jobs[i].weekly = false }
    plan.jobs[i].result = draft
    plan.jobs[i].finished = Date()
    plan.lastRun = Date()
    save()
    if !broken {
      try? FileManager.default.removeItem(at: output)
      try? FileManager.default.removeItem(at: dir)
    }
    refresh()
  }
}
