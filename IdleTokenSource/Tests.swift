import Foundation

@main struct Tests {
  static func dualLimits() throws {
    let now = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
    let week = now.addingTimeInterval(60 * 3600)
    let short = now.addingTimeInterval(2700)
    func window(_ minutes: Int, _ percent: Double, _ date: Date) -> [String: Any] {
      [
        "windowDurationMins": minutes, "usedPercent": percent,
        "resetsAt": date.timeIntervalSince1970,
      ]
    }
    let weekly = window(10080, 15, week)
    let five = window(300, 30, short)
    var data: [String: Any] = ["planType": "plus", "primary": five, "secondary": weekly]
    let u = try Bridge.windows(data, at: now)
    precondition(u.left == 85 && u.reset == week && u.short?.left == 70 && u.nextReset == short)
    data["primary"] = weekly
    data["secondary"] = five
    let reverse = try Bridge.windows(data, at: now)
    precondition(reverse.short == u.short && reverse.reset == week)
    for invalid: Any in [
      NSNull(), weekly, window(300, 15, now), window(60, 1, short), window(300, -1, short),
      window(300, 110, short), window(300, 5, week), "bad",
    ] {
      data["secondary"] = invalid
      precondition((try? Bridge.windows(data, at: now)) == nil)
    }
    data["secondary"] = NSNull()
    data["planType"] = "prolite"
    let pro = try Bridge.windows(data, at: now)
    precondition(pro.short == nil && pro.left == 85)
    data["primary"] = five
    precondition((try? Bridge.windows(data, at: now)) == nil)
    var plan = Plan()
    plan.jobs = [Job(prompt: "A", minutes: 10), Job(prompt: "B", priority: 3, minutes: 30)]
    plan.enabled = true
    plan.record(u)
    func pick(_ x: Usage) -> UUID? { plan.decision(x, idleSeconds: 1800, now: x.date).1 }
    precondition(pick(u) == plan.jobs[1].id)
    plan.earlyWindows = false
    precondition(pick(u) == nil)
    plan.earlyWindows = true
    plan.shortLead = 30
    precondition(pick(u) == nil)
    plan.shortLead = 60
    var low = u
    low.left = 12
    precondition(pick(low) == nil)
    low = u
    low.short = AllowanceWindow(left: 15, reset: short)
    precondition(pick(low) == nil && plan.stopReason(low, now: now) != nil)
    low.short = AllowanceWindow(left: 45, reset: short)
    precondition(pick(low) == plan.jobs[0].id)
    precondition(pick(pro) == nil)
    precondition(plan.decision(u, idleSeconds: 1800, now: short).1 == nil)
    var tooLate = u
    tooLate.date = short.addingTimeInterval(-400)
    plan.record(tooLate)
    precondition(pick(tooLate) == nil)
    plan.jobs[0].weekly = true
    plan.jobs[0].state = "Done"
    plan.runs = plan.cap
    var fresh = u
    fresh.date = short.addingTimeInterval(10)
    fresh.short = AllowanceWindow(left: 100, reset: short.addingTimeInterval(18000))
    precondition(plan.stopReason(fresh, now: fresh.date) != nil)
    plan.record(fresh)
    precondition(
      plan.runs == plan.cap && plan.jobs.count == 2 && plan.cycle == week
        && plan.insights?.previous.isEmpty == true)
    precondition(plan.shortStats?.endings.count == 1 && plan.shortStats?.endings.first?.left == 70)
    precondition(plan.pattern?.last?.left == 85 && plan.shortStats?.usage.last?.left == 100)
    let copy = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
    precondition(copy.shortStats?.endings.count == 1 && copy.fiveReserve == 15)
    var weeklyOnly = Plan()
    weeklyOnly.enabled = true
    weeklyOnly.jobs = [Job(prompt: "Final hours")]
    var soon = u
    soon.reset = now.addingTimeInterval(3 * 3600)
    soon.short = AllowanceWindow(left: 2, reset: short)
    weeklyOnly.record(soon)
    precondition(weeklyOnly.decision(soon, idleSeconds: 2000, now: now).1 == nil)
    print(
      "Dual limits, reversed fields, incomplete readings, reserve gates, priority, rollover isolation and persistence passed"
    )
  }
  static func main() throws {
    try dualLimits()
    let now = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
    let reset = now.addingTimeInterval(36000)
    var u = Usage(left: 55, reset: reset, date: now)
    var p = Plan()
    p.record(u)
    p.jobs = [Job(prompt: "A", weekly: true), Job(prompt: "B", priority: 3)]
    func next() -> UUID? { p.decision(u, idleSeconds: 3600, now: now).1 }
    precondition(next() == nil)
    p.enabled = true
    precondition(next() == p.jobs[1].id)
    precondition(p.decision(u, idleSeconds: 0, now: now).1 == nil)
    precondition(p.decision(u, idleSeconds: 3600, now: now.addingTimeInterval(121)).1 == nil)
    p.runs = p.cap
    precondition(next() == nil)
    p.runs = 0
    u.left = 11
    precondition(next() == nil)
    u.left = 55
    p.jobs[0].state = "Done"
    p.runs = 1
    u.reset = reset.addingTimeInterval(1)
    p.record(u)
    precondition(p.runs == 1 && p.jobs.count == 2)
    u.date = reset.addingTimeInterval(5)
    u.reset = reset.addingTimeInterval(540000)
    p.record(u)
    p.record(u)
    precondition(p.jobs.count == 3 && next() == nil)
    var l: [String: Any] = [
      "limitId": "codex",
      "credits": ["hasCredits": false, "unlimited": false, "balance": "0"] as [String: Any],
      "primary": [
        "windowDurationMins": 10080, "usedPercent": 1, "resetsAt": reset.timeIntervalSince1970,
      ] as [String: Any],
    ]
    let read = try Bridge.parse(["rateLimits": l])
    precondition(read.left == 99)
    l["secondary"] = l["primary"]
    precondition((try? Bridge.parse(["rateLimits": l])) == nil)
    l["secondary"] = nil
    l["credits"] = ["hasCredits": true]
    precondition((try? Bridge.parse(["rateLimits": l])) == nil)
    var analytics = Insights()
    analytics.record(Usage(left: 47, reset: reset, date: now), attempts: 0)
    analytics.observe(now.addingTimeInterval(300), from: now, idle: 400)
    precondition(analytics.current?.observed == 0)
    for index in 1...12 {
      let tick = now.addingTimeInterval(Double(10 * index))
      analytics.observe(tick, from: tick.addingTimeInterval(-10), idle: 500)
    }
    precondition(analytics.current?.idleMinutes == 2)
    analytics.record(
      Usage(left: 91, reset: reset.addingTimeInterval(604800), date: reset.addingTimeInterval(60)),
      attempts: 0)
    precondition(analytics.previous.count == 1 && !analytics.previous[0].reliable)
    var week = Week(
      reset: reset, observed: 100000, remaining: 45, sampled: reset.addingTimeInterval(-60))
    week.spans = [
      Quiet(begin: reset.addingTimeInterval(-36 * 3600), end: reset.addingTimeInterval(-33 * 3600))
    ]
    analytics.previous = [week]
    precondition(analytics.suggest(Plan()) == nil)
    analytics.previous.append(week)
    precondition(analytics.suggest(Plan())?.hours == 48)
    week.spans = [
      Quiet(begin: reset.addingTimeInterval(-7200), end: reset.addingTimeInterval(-600))
    ]
    analytics.previous = [week, week]
    precondition(analytics.suggest(Plan())?.hours == 24)
    let schedule = Schedule(
      id: "test", name: "Review", prompt: "Review this", rule: "", active: true)
    let boost = schedule.boost()
    precondition(!p.eligible(boost, []) && p.eligible(boost, [schedule]))
    let changed = Schedule(id: "test", name: "Review", prompt: "Changed", rule: "", active: true)
    precondition(!p.eligible(boost, [changed]))
    var paused = Plan()
    paused.enabled = true
    paused.jobs = [boost]
    let fresh = Usage(left: 80, reset: reset, date: now)
    paused.record(fresh)
    precondition(paused.decision(fresh, idleSeconds: 3600, now: now).1 == nil)
    precondition(
      paused.decision(fresh, idleSeconds: 3600, now: now, schedules: [schedule]).1 == boost.id)
    let saved = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(paused))
    precondition(saved.jobs.first?.source == "test")
    print("Usage, rollover, sleep gaps, 24/48h recommendations and boost checks passed")
    var learn = Pattern()
    learn.read(Usage(left: 100, reset: reset, date: now.addingTimeInterval(-900)), running: false)
    learn.read(Usage(left: 98, reset: reset, date: now.addingTimeInterval(-600)), running: false)
    learn.read(Usage(left: 94, reset: reset, date: now.addingTimeInterval(-300)), running: true)
    learn.read(Usage(left: 88, reset: reset, date: now.addingTimeInterval(1800)), running: false)
    precondition(learn.other == 2 && learn.mixed == 4)
    precondition(abs(learn.hours.values.map { $0.points }.reduce(0, +) - 2) < 0.001)
    let wake = learn.hours
    learn.activity(from: now, to: now.addingTimeInterval(3000), idle: 5000)
    precondition(
      learn.hours.count == wake.count && learn.hours.values.allSatisfy { $0.tracked == 0 })
    var test = Plan()
    test.enabled = true
    test.jobs = [Job(prompt: "short")]
    let start = Usage(left: 93, reset: now.addingTimeInterval(80 * 3600), date: now)
    test.record(start)
    precondition(test.strategy(start).window == 48)
    let initial = test.forecast(start)
    for hour in 1...96 {
      let k = Pattern.key(now.addingTimeInterval(-Double(hour) * 3600))
      test.pattern?.hours[k] = Hour(tracked: 3600, quiet: 3600, coverage: 3600, points: 0)
    }
    precondition(test.strategy(start).window == 120 && test.strategy(start).wait == 10)
    precondition(test.forecast(start) < initial)
    precondition(test.decision(start, idleSeconds: 900, now: now).1 != nil)
    test.adaptive = false
    precondition(
      test.strategy(start).window == 48 && test.decision(start, idleSeconds: 900, now: now).1 == nil
    )
    test.adaptive = true
    for i in 1...4 {
      let k = Pattern.key(now.addingTimeInterval(-Double(i) * 86400))
      test.pattern?.hours[k] = Hour(tracked: 3600, quiet: 0, coverage: 3600, points: 6)
    }
    precondition(test.strategy(start).wait > test.idle)
    var near = start
    near.reset = now.addingTimeInterval(3600)
    test.cycle = near.reset
    precondition(test.strategy(near).wait == 5)
    near.left = test.reserve
    precondition(test.decision(near, idleSeconds: 5000, now: now).1 == nil)
    test.pattern?.costs[10] = [1, 1, 1]
    precondition(test.estimate(test.jobs[0]) == 3)
    let persisted = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(test))
    precondition(persisted.automatic && persisted.pattern?.hours.count == test.pattern?.hours.count)
    let weekdays = Profile(Pattern(), ["2026-12-07": 100, "2026-12-14": 200], now: now)
    precondition(weekdays.dayTokens[0] == 150)
    print(
      "Adaptive windows, idle waits, mixed use, activity gaps, demand, cost learning and manual mode passed"
    )
    if CommandLine.arguments.contains("--live") {
      let value = try Bridge.read(URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
      print(value.left, value.reset)
    }
  }
}
