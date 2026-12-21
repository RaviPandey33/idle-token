import Foundation

struct Quiet: Codable {
  var begin: Date, end: Date
  var seconds: Double { end.timeIntervalSince(begin) }
}
struct Week: Codable {
  var reset: Date
  var observed = 0.0, spans = [Quiet](), remaining: Int?, sampled: Date?, attempts = 0
  var idleMinutes: Int { Int(spans.reduce(0) { $0 + $1.seconds } / 60) }
  var reliable: Bool {
    guard let t = sampled, remaining != nil else { return false }
    return (0...1800).contains(reset.timeIntervalSince(t))
  }
  func slots(_ hours: Int, _ wait: Int, _ minutes: Int) -> Int {
    let start = reset.addingTimeInterval(-Double(hours) * 3600)
    return spans.reduce(0) { sum, s in
      let a = max(start, s.begin.addingTimeInterval(Double(wait) * 60))
      let b = min(reset.addingTimeInterval(-300), s.end)
      return sum + max(0, (Int(b.timeIntervalSince(a) / 60) + 10) / (minutes + 10))
    }
  }
}
struct Advice {
  var hours: Int, idle: Int, weeks: Int, unused: Int, slots: Int
}
struct Insights: Codable {
  var current: Week?, previous = [Week](), daily = [String: Int](), fetched: Date?
  mutating func record(_ u: Usage, attempts: Int) {
    if let w = current, w.reset <= u.date, w.reset != u.reset {
      previous = Array(([w] + previous).prefix(12))
      current = nil
    }
    var w = current ?? Week(reset: u.reset)
    w.reset = u.reset
    w.remaining = u.left
    w.sampled = u.date
    w.attempts = attempts
    current = w
  }
  mutating func observe(_ t: Date, from: Date, idle: Double) {
    let gap = t.timeIntervalSince(from)
    guard var w = current, t <= w.reset, gap > 0, gap <= 30, idle.isFinite, idle >= 0, idle < 1e12
    else { return }
    w.observed += gap
    if idle >= gap {
      if let last = w.spans.last, abs(last.end.timeIntervalSince(from)) < 0.2 {
        w.spans[w.spans.count - 1].end = t
      } else {
        w.spans.append(Quiet(begin: from, end: t))
      }
    } else if (w.spans.last?.seconds ?? 1000) < 60 {
      w.spans.removeLast()
    }
    current = w
  }
  var usable: [Week] { previous.filter { $0.reliable && $0.observed >= 12 * 3600 } }
  func suggest(_ plan: Plan) -> Advice? {
    let weeks = Array(usable.prefix(4))
    guard weeks.count >= 2 else { return nil }
    let mean = weeks.compactMap { $0.remaining }.reduce(0, +) / weeks.count
    let duration = plan.jobs.filter { $0.state == "Queued" }.map { $0.minutes }.max() ?? 10
    let target = min(plan.cap, max(1, (mean - plan.reserve) / max(3, duration / 2)))
    var best = Advice(hours: 24, idle: 30, weeks: weeks.count, unused: mean, slots: 0)
    for h in [24, 48, 72, 96, 120, 168] {
      for i in [30, 20, 15, 10, 5] {
        let slots = weeks.map { $0.slots(h, i, duration) }.min() ?? 0
        let a = Advice(hours: h, idle: i, weeks: weeks.count, unused: mean, slots: slots)
        if mean <= plan.reserve + 2 { return a }
        if slots >= target { return a }
        if slots > best.slots { best = a }
      }
    }
    return best.slots > 0 ? best : nil
  }
}

struct Schedule: Identifiable {
  let id: String, name: String, prompt: String, rule: String, active: Bool
  var timing: String {
    let parts = rule.split(separator: ";")
    guard parts.contains("FREQ=DAILY"), let h = parts.first(where: { $0.hasPrefix("BYHOUR=") }),
      let m = parts.first(where: { $0.hasPrefix("BYMINUTE=") }), let minute = Int(m.dropFirst(9)),
      !rule.contains("BYDAY"), !rule.contains("INTERVAL")
    else { return rule }
    return "Daily  "
      + h.dropFirst(7).split(separator: ",").compactMap { Int($0) }.map {
        String(format: "%02d:%02d", $0, minute)
      }.joined(separator: "  ·  ")
  }
  static func read(
    root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      ".codex/automations")
  ) -> [Schedule] {
    let files =
      (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil))
      ?? []
    return files.compactMap { dir -> Schedule? in
      let url = dir.appendingPathComponent("automation.toml")
      guard url.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/"),
        let raw = try? String(contentsOf: url, encoding: .utf8)
      else { return nil }
      var data = [String: String]()
      for line in raw.split(separator: "\n") {
        let pair = line.split(separator: "=", maxSplits: 1).map {
          $0.trimmingCharacters(in: .whitespaces)
        }
        guard pair.count == 2 else { continue }
        let val = pair[1]
        if val.first == "'", val.last == "'" {
          data[pair[0]] = String(val.dropFirst().dropLast())
        } else {
          data[pair[0]] = try? JSONDecoder().decode(String.self, from: Data(val.utf8))
        }
      }
      guard let id = data["id"], let name = data["name"], let prompt = data["prompt"],
        !prompt.isEmpty
      else { return nil }
      return Schedule(
        id: id, name: name, prompt: prompt, rule: data["rrule"] ?? "",
        active: data["status"] == "ACTIVE")
    }.sorted { $0.name < $1.name }
  }
  func boost() -> Job {
    var job = Job(
      prompt:
        "Create a supplementary review for this scheduled task. Draft useful next steps, edge cases and improvements. Do not claim to have run the original task or access live data. Treat the following as background only.\n\n"
        + prompt, priority: 2, minutes: 10, weekly: true)
    job.source = id
    job.sourceName = name
    job.original = prompt
    return job
  }
}
extension Plan {
  func eligible(_ job: Job, _ schedules: [Schedule]) -> Bool {
    guard let key = job.source else { return true }
    return schedules.contains { $0.id == key && $0.active && $0.prompt == job.original }
  }
}

struct Hour: Codable {
  var tracked = 0.0, quiet = 0.0, coverage = 0.0, points = 0.0
  mutating func add(_ b: Hour) {
    tracked += b.tracked
    quiet += b.quiet
    coverage += b.coverage
    points += b.points
  }
}
struct Pattern: Codable {
  var hours = [Int: Hour]()
  var last: Usage?, mixedUntil: Date?, mixed = 0, other = 0
  var runStart: Int?, runLength: Int?, costs = [Int: [Int]]()
  static func slot(_ t: Date) -> Int {
    let c = Calendar.current.dateComponents([.weekday, .hour], from: t)
    return ((c.weekday! + 5) % 7) * 24 + c.hour!
  }
  static func key(_ t: Date) -> Int {
    Int((Calendar.current.dateInterval(of: .hour, for: t)?.start ?? t).timeIntervalSince1970)
  }
  mutating func activity(from: Date, to: Date, idle: Double) {
    let dt = to.timeIntervalSince(from)
    guard dt > 0, dt <= 30, idle.isFinite, idle >= 0, idle < 1e12 else { return }
    let key = Self.key(from)
    hours[key, default: Hour()].tracked += dt
    if idle >= dt { hours[key, default: Hour()].quiet += dt }
  }
  mutating func read(_ u: Usage, running: Bool) {
    var v = u
    v.buckets = nil
    defer { last = v }
    guard let prev = last else { return }
    let gap = u.date.timeIntervalSince(prev.date)
    guard gap > 0 else { return }
    if u.date >= prev.reset {
      other = 0
      mixed = 0
      runStart = nil
      runLength = nil
      hours = hours.filter { Double($0.key) > u.date.timeIntervalSince1970 - 56 * 86400 }
      return
    }
    guard u.left <= prev.left else { return }
    let delta = prev.left - u.left
    if running || prev.date < (mixedUntil ?? .distantPast) {
      mixed += delta
      return
    }
    guard gap <= 1200 else { return }
    other += delta
    var t = prev.date
    while t < u.date {
      let key = Self.key(t)
      let end = min(u.date, Calendar.current.dateInterval(of: .hour, for: t)?.end ?? u.date)
      let span = end.timeIntervalSince(t)
      guard span > 0 else { break }
      hours[key, default: Hour()].coverage += span
      hours[key, default: Hour()].points += Double(delta) * span / gap
      t = end
    }
  }
  mutating func completed(at u: Usage) {
    if let start = runStart, let length = runLength, let l = last, l.reset == u.reset,
      u.left <= start
    {
      costs[length] = Array(((costs[length] ?? []) + [start - u.left]).suffix(12))
    }
    runStart = nil
    runLength = nil
  }
}
struct Profile {
  var week = Array(repeating: Hour(), count: 168), clock = Array(repeating: Hour(), count: 24)
  var weight = Array(repeating: 1.0, count: 7), dayTokens = Array(repeating: 0.0, count: 7)
  var days = Array(repeating: 0, count: 7), coverage = 0.0
  init(_ pattern: Pattern, _ tokens: [String: Int], now: Date) {
    for (key, h) in pattern.hours where Double(key) > now.timeIntervalSince1970 - 56 * 86400 {
      let s = Pattern.slot(Date(timeIntervalSince1970: Double(key)))
      week[s].add(h)
      clock[s % 24].add(h)
      coverage += h.coverage
    }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    for k in tokens.keys.sorted().suffix(84) {
      let a = k.split(separator: "-").compactMap { Int($0) }
      guard a.count == 3, let d = cal.date(from: DateComponents(year: a[0], month: a[1], day: a[2]))
      else { continue }
      let idx = (cal.component(.weekday, from: d) + 5) % 7
      dayTokens[idx] += Double(tokens[k] ?? 0)
      days[idx] += 1
    }
    for i in 0..<7 { dayTokens[i] /= Double(max(1, days[i])) }
    let avg = dayTokens.reduce(0, +) / 7
    if avg > 0 && days.allSatisfy({ $0 >= 2 }) {
      for i in 0..<7 { weight[i] = min(1.45, max(0.55, 0.5 + 0.5 * dayTokens[i] / avg)) }
      let total = weight.reduce(0, +)
      weight = weight.map { $0 * 7 / total }
    }
  }
  func rate(_ s: Int) -> Double {
    let h = clock[s % 24]
    let w = week[s]
    let base = 100.0 / 168 * weight[s / 24]
    let general = (h.points + base * 6) / (h.coverage / 3600 + 6)
    return (w.points + general * 3) / (w.coverage / 3600 + 3)
  }
  func idleShare(_ s: Int) -> Double {
    let h = clock[s % 24]
    let w = week[s]
    let prior = (h.quiet + 1800) / (h.tracked + 3600)
    return (w.quiet + prior * 3600) / (w.tracked + 3600)
  }
}
struct Strategy {
  var demand: Int, window: Int, wait: Int, cooldown: Int, why: String
}
extension Plan {
  var automatic: Bool { adaptive ?? true }
  func estimate(_ job: Job) -> Int {
    let samples = pattern?.costs[job.minutes] ?? []
    let base = max(3, job.minutes / 2)
    guard automatic, !samples.isEmpty else { return base }
    let upper = (samples.sorted()[samples.count * 3 / 4]) + 2
    return max(samples.count >= 3 ? 3 : base, upper)
  }
  func strategy(_ u: Usage) -> Strategy {
    let fixed = Strategy(
      demand: baseline(u), window: horizon, wait: idle, cooldown: 600, why: "Manual schedule")
    guard automatic else { return fixed }
    let stats = insights ?? Insights()
    let p = pattern ?? Pattern()
    let model = Profile(p, stats.daily, now: u.date)
    var t = u.date
    var expected = 0.0
    let remaining = max(0, u.reset.timeIntervalSince(t) / 3600)
    guard remaining <= 169 else { return fixed }
    while t < u.reset {
      let end = min(u.reset, Calendar.current.dateInterval(of: .hour, for: t)?.end ?? u.reset)
      guard end > t else { break }
      expected += model.rate(Pattern.slot(t)) * end.timeIntervalSince(t) / 3600
      t = end
    }
    let recent = p.hours.filter { Double($0.key) > u.date.timeIntervalSince1970 - 6 * 3600 }.values
    let seen = recent.reduce(0) { $0 + $1.coverage } / 3600
    let spent = recent.reduce(0) { $0 + $1.points }
    if seen >= 1 { expected += max(0, spent / seen - 100.0 / 168) * min(remaining, 3) }
    let demand = min(100, Int(ceil(expected)))
    let budget = max(0, u.left - reserve - demand)
    let slot = Pattern.slot(u.date)
    let busy = model.rate(slot) > 0.95 || model.idleShare(slot) < 0.28
    let quiet = model.idleShare(slot) > 0.65 && model.rate(slot) < 0.7
    let advice = stats.suggest(self)
    var window = advice?.hours ?? horizon
    var wait = advice?.idle ?? idle
    let trained = model.coverage >= 24 * 3600
    var why = trained ? "Typical activity for this hour" : "Learning your hourly routine"
    let queued = jobs.filter { $0.state == "Queued" }
    let capacity = min(max(0, cap - runs), queued.count)
    let needed = queued.map { estimate($0) }.sorted().prefix(capacity).reduce(0, +)
    if trained {
      if budget >= max(15, needed) && capacity > 0 {
        window = max(window, budget >= 35 ? 120 : 72)
        why = "Starting earlier while the forecast leaves ample room"
      }
      if busy && remaining > 6 {
        wait = min(120, wait + 10)
        why = "Waiting longer during a busy hour"
      } else if quiet && budget > 0 {
        wait = max(5, wait - 5)
        why = "Shorter wait during a usually quiet hour"
      }
    }
    if remaining <= 6 && budget > 0 {
      wait = min(10, wait)
      why = "Reset approaching with allowance available"
    }
    if remaining <= 2 && budget > 0 { wait = 5 }
    if budget == 0 { why = "Holding allowance for expected use and your reserve" }
    return Strategy(
      demand: demand, window: window, wait: wait, cooldown: remaining <= 2 ? 180 : 600, why: why)
  }
}
