import Foundation

struct Usage: Codable {
  var left: Int, reset: Date, date = Date(), buckets: [String: Int]? = nil,
    short: AllowanceWindow? = nil
}
struct Job: Identifiable, Codable {
  var id = UUID(), prompt = "", priority = 2, minutes = 10, weekly = false, state = "Queued",
    result = "", finished: Date? = nil, source: String? = nil, sourceName: String? = nil,
    original: String? = nil
}
struct Plan: Codable {
  var jobs = [Job](), history = [Usage](), reserve = 10, horizon = 48, idle = 15, cap = 4, runs = 0
  var insights: Insights?
  var shortStats: WindowHistory?, shortReserve: Int?, shortLead: Int?, earlyWindows: Bool?
  var pattern: Pattern?, adaptive: Bool?
  var cycle: Date?, enabled = false, lastRun: Date?
  mutating func record(_ u: Usage) {
    if pattern == nil {
      var learned = Pattern()
      if runs == 0 { for sample in history { learned.read(sample, running: false) } }
      pattern = learned
    }
    let working = jobs.contains { $0.state == "Running" }
    if let sample = u.shortReading {
      var five = shortStats ?? WindowHistory()
      five.record(sample, running: working)
      shortStats = five
    }
    if !working && pattern?.runStart != nil { pattern?.completed(at: u) }
    pattern?.read(u, running: working)
    var stats = insights ?? Insights()
    if let days = u.buckets {
      stats.daily = days
      stats.fetched = u.date
    }
    stats.record(u, attempts: cycle == nil || cycle! <= u.date ? 0 : runs)
    insights = stats
    if let previous = cycle, previous != u.reset, previous > u.date {
      cycle = u.reset
    }
    if cycle != u.reset {
      cycle = u.reset
      runs = 0
      history = []
      for i in jobs.indices where jobs[i].weekly && jobs[i].state == "Done" {
        var copy = jobs[i]
        jobs[i].weekly = false
        copy.id = UUID()
        copy.result = ""
        copy.finished = nil
        copy.state = "Queued"
        jobs.append(copy)
      }
    }
    if let h = history.last, u.date.timeIntervalSince(h.date) < 900 && h.left == u.left {
      return
    } else {
      var sample = u
      sample.buckets = nil
      history.append(sample)
    }
  }
  func forecast(_ u: Usage) -> Int { strategy(u).demand }
  func baseline(_ u: Usage) -> Int {
    let hours = max(0, u.reset.timeIntervalSince(u.date) / 3600)
    let recent = history.filter { u.date.timeIntervalSince($0.date) <= 86400 }
    var rate = 100.0 / 168
    if let start = recent.first {
      let elapsed = u.date.timeIntervalSince(start.date) / 3600
      if elapsed >= 2 { rate = max(rate, Double(start.left - u.left) / elapsed) }
    }
    return min(100, Int(ceil(rate * hours)))
  }
  func available(_ u: Usage) -> Int { max(0, u.left - reserve - forecast(u)) }
  func decision(_ u: Usage, idleSeconds: Double, now: Date = Date(), schedules: [Schedule] = [])
    -> (String, UUID?)
  {
    guard enabled else { return ("Automation paused", nil) }
    let sec = u.reset.timeIntervalSince(now)
    guard u.reset == cycle, sec > 0, (0...120).contains(now.timeIntervalSince(u.date)) else {
      return ("Waiting for fresh usage", nil)
    }
    if expectsShort && u.short == nil { return ("Waiting for the five-hour limit", nil) }
    if let five = u.short {
      guard five.reset > now, shortStats?.usage.last?.reset == five.reset else {
        return ("Refreshing the five-hour limit", nil)
      }
    }
    guard runs < cap else { return ("Weekly task cap reached", nil) }
    guard jobs.contains(where: { $0.state == "Queued" }) else { return ("Waiting for tasks", nil) }
    let timing = strategy(u)
    let shortOpen = inShortWindow(u, now: now)
    if !shortOpen && sec > Double(timing.window) * 3600 && u.short != nil && useEarlyWindows {
      return ("Waiting for the final \(leadMinutes) min of a five-hour window", nil)
    }
    guard shortOpen || sec <= Double(timing.window) * 3600 else {
      return ("Outside the final \(timing.window) hours", nil)
    }
    guard idleSeconds.isFinite, idleSeconds >= 0, idleSeconds < 1e12,
      idleSeconds >= Double(timing.wait * 60)
    else { return ("Waiting for \(timing.wait) idle minutes", nil) }
    if let t = lastRun, now.timeIntervalSince(t) < Double(timing.cooldown) {
      return ("Cooling down between tasks", nil)
    }
    let sorted = jobs.filter { $0.state == "Queued" && eligible($0, schedules) }.sorted {
      $0.priority > $1.priority
    }
    if sorted.isEmpty { return ("Check linked schedules", nil) }
    let fitting = sorted.filter {
      u.nextReset.timeIntervalSince(now) > Double($0.minutes * 60 + 300)
    }
    guard !fitting.isEmpty else { return ("Waiting for enough time before reset", nil) }
    let weekly = fitting.filter { u.left - reserve - timing.demand >= estimate($0) }
    guard !weekly.isEmpty else { return ("Protecting the weekly allowance", nil) }
    let remaining = fiveAvailable(u)
    if let j = weekly.first(where: { u.short == nil || remaining >= fiveEstimate($0) }) {
      return ("Ready", j.id)
    }
    return ("Protecting the five-hour allowance", nil)
  }
}
enum Issue: Error { case message(String) }
struct Bridge {
  static let paths = [
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/codex").path,
    "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
    "/Applications/Codex.app/Contents/Resources/codex", "/opt/homebrew/bin/codex",
    "/usr/local/bin/codex",
  ]
  static func process(_ args: [String], _ dir: URL) throws -> Process {
    guard let path = paths.first(where: FileManager.default.isExecutableFile) else {
      throw Issue.message("Install Codex and sign in with ChatGPT.")
    }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.currentDirectoryURL = dir
    var env = ProcessInfo.processInfo.environment.filter {
      ["HOME", "USER", "LANG", "TMPDIR", "LOGNAME"].contains($0.key)
    }
    env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
    p.environment = env
    p.standardError = FileHandle.nullDevice
    return p
  }
  static func parse(_ r: [String: Any]) throws -> Usage {
    guard let l = r["rateLimits"] as? [String: Any], l["limitId"] as? String == "codex",
      let c = l["credits"] as? [String: Any], c["hasCredits"] as? Bool == false,
      c["unlimited"] as? Bool == false,
      let bal = c["balance"] as? String, Double(bal) == 0,
      l["spendControlReached"] as? Bool != true, l["rateLimitReachedType"] as? String == nil
    else { throw Issue.message("Paused. Check paid credits, spending controls and usage limits.") }
    return try windows(l, at: Date())
  }
  static func read(_ dir: URL, includeTokens: Bool = false) throws -> Usage {
    let p = try process(["app-server"], dir)
    let input = Pipe()
    let output = Pipe()
    p.standardInput = input
    p.standardOutput = output
    try p.run()
    defer { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 25) { if p.isRunning { p.terminate() } }
    var buf = Data()
    func send(_ data: [String: Any]) throws {
      try input.fileHandleForWriting.write(
        contentsOf: JSONSerialization.data(withJSONObject: data) + Data([10]))
    }
    func rpc(_ id: Int, _ method: String, _ params: [String: Any]) throws -> [String: Any] {
      try send(["id": id, "method": method, "params": params])
      while buf.count < 4_000_000 {
        if let end = buf.firstIndex(of: 10) {
          let line = buf[..<end]
          buf.removeSubrange(...end)
          guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
            obj["id"] as? Int == id
          else { continue }
          if let result = obj["result"] as? [String: Any] { return result }
          break
        }
        let data = output.fileHandleForReading.availableData
        if data.isEmpty { break }
        buf.append(data)
      }
      throw Issue.message("Usage unavailable. Check Codex sign-in or connection.")
    }
    _ = try rpc(1, "initialize", ["clientInfo": ["name": "idletoken", "version": "0.5.0"]])
    try send(["method": "initialized"])
    let auth = try rpc(2, "account/read", ["refreshToken": false])
    guard let account = auth["account"] as? [String: Any], account["type"] as? String == "chatgpt"
    else { throw Issue.message("Sign in to Codex with ChatGPT.") }
    var limits = try rpc(3, "account/rateLimits/read", [:])
    if (account["planType"] as? String) == "plus",
      var snapshot = limits["rateLimits"] as? [String: Any]
    {
      snapshot["planType"] = "plus"
      limits["rateLimits"] = snapshot
    }
    var u = try parse(limits)
    if includeTokens, let info = try? rpc(4, "account/usage/read", [:]),
      let rows = info["dailyUsageBuckets"] as? [[String: Any]]
    {
      var days = [String: Int]()
      for row in rows {
        if let d = row["startDate"] as? String, let n = row["tokens"] as? Int, n >= 0 {
          days[String(d.prefix(10))] = n
        }
      }
      if !days.isEmpty { u.buckets = days }
    }
    return u
  }
  static func worker(_ dir: URL) throws -> Process {
    let p = try process(
      [
        "exec", "--disable", "apps", "--disable", "hooks", "--disable", "computer_use",
        "--ignore-user-config", "--ignore-rules", "--no-subagents", "--ephemeral",
        "--skip-git-repo-check", "--sandbox", "read-only", "-c", "forced_login_method=\"chatgpt\"",
        "-c", "web_search=\"disabled\"", "-c", "features.shell_tool=false", "-o", "answer.md", "-",
      ], dir)
    p.standardOutput = FileHandle.nullDevice
    return p
  }
}
