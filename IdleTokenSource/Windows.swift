import CoreFoundation
import Foundation

struct AllowanceWindow: Codable, Equatable {
  let left: Int
  let reset: Date
}

extension Usage {
  var nextReset: Date { min(reset, short?.reset ?? reset) }

  var shortReading: Usage? {
    guard let s = short else { return nil }
    return Usage(left: s.left, reset: s.reset, date: date)
  }
}

struct WindowHistory: Codable {
  var usage = Pattern()
  var endings = [Usage]()

  mutating func record(_ sample: Usage, running: Bool) {
    if let previous = usage.last, previous.reset <= sample.date, sample.reset != previous.reset {
      endings = Array(([previous] + endings).prefix(100))
    }
    if !running && usage.runStart != nil { usage.completed(at: sample) }
    usage.read(sample, running: running)
  }

  func demand(_ u: Usage) -> Int {
    guard let s = u.short else { return 0 }
    let profile = Profile(usage, [:], now: u.date)
    var t = u.date
    var total = 0.0
    while t < s.reset {
      let end = min(Calendar.current.dateInterval(of: .hour, for: t)?.end ?? s.reset, s.reset)
      guard end > t else { return 100 }
      let slot = Pattern.slot(t)
      let clock = profile.clock[slot % 24]
      let day = profile.week[slot]
      let hourly = (clock.points + 20 * 4) / (clock.coverage / 3600 + 4)
      let rate = (day.points + 3 * hourly) / (day.coverage / 3600 + 3)
      total += rate * end.timeIntervalSince(t) / 3600
      t = end
    }
    return min(100, Int(ceil(total)))
  }
}

extension Plan {
  var fiveReserve: Int { shortReserve ?? 15 }
  var leadMinutes: Int { shortLead ?? 60 }
  var useEarlyWindows: Bool { earlyWindows ?? automatic }
  var expectsShort: Bool { shortStats != nil }

  func fiveAvailable(_ u: Usage) -> Int {
    guard let s = u.short else { return 0 }
    return max(0, s.left - fiveReserve - (shortStats ?? WindowHistory()).demand(u))
  }

  func fiveEstimate(_ job: Job) -> Int {
    let fallback = max(5, job.minutes)
    guard automatic, let samples = shortStats?.usage.costs[job.minutes], !samples.isEmpty else {
      return fallback
    }
    let upper = samples.sorted()[samples.count * 3 / 4] + 3
    return max(samples.count >= 3 ? 5 : fallback, upper)
  }

  func inShortWindow(_ u: Usage, now: Date) -> Bool {
    guard useEarlyWindows, let s = u.short else { return false }
    let remaining = s.reset.timeIntervalSince(now)
    return remaining > 0 && remaining <= Double(leadMinutes * 60)
  }

  func stopReason(_ u: Usage, now: Date) -> String? {
    if u.nextReset <= now || u.reset != cycle || shortStats?.usage.last?.reset != u.short?.reset {
      return "Allowance window changed"
    }
    if u.left <= reserve || (automatic && available(u) == 0) { return "Weekly reserve reached" }
    if u.short != nil && fiveAvailable(u) == 0 { return "Five-hour reserve reached" }
    return nil
  }
}

extension Bridge {
  static func windows(_ limits: [String: Any], at now: Date) throws -> Usage {
    var found = [Int: AllowanceWindow]()
    for key in ["primary", "secondary"] {
      guard let value = limits[key], !(value is NSNull) else { continue }
      guard let w = value as? [String: Any],
        let duration = w["windowDurationMins"] as? Int,
        duration == 300 || duration == 10080, found[duration] == nil,
        let percent = w["usedPercent"] as? NSNumber, CFGetTypeID(percent) != CFBooleanGetTypeID(),
        (0...100).contains(percent.doubleValue),
        let stamp = w["resetsAt"] as? NSNumber
      else {
        throw Issue.message("Unsupported or incomplete Codex limits. Waiting for a fresh reading.")
      }
      let reset = Date(timeIntervalSince1970: stamp.doubleValue)
      guard reset > now, reset.timeIntervalSince(now) <= Double(duration * 60 + 60) else {
        throw Issue.message("Waiting for Codex to confirm the next reset.")
      }
      found[duration] = AllowanceWindow(left: 100 - Int(ceil(percent.doubleValue)), reset: reset)
    }
    guard let week = found[10080] else { throw Issue.message("Weekly Codex limit unavailable.") }
    if (limits["planType"] as? String)?.lowercased() == "plus" && found[300] == nil {
      throw Issue.message("Waiting for both five-hour and weekly Plus limits.")
    }
    return Usage(left: week.left, reset: week.reset, date: now, short: found[300])
  }
}
