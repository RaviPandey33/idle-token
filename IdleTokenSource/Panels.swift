import SwiftUI

struct AnalyticsPanel: View {
  @ObservedObject var m: Model
  var stats: Insights { m.plan.insights ?? Insights() }
  func duration(_ minutes: Int) -> String { "\(minutes/60)h \(minutes%60)m" }
  func metric(_ title: String, _ value: String, _ note: String) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title).foregroundStyle(.secondary)
      Text(value).font(.title2.bold()).monospacedDigit()
      Text(note).font(.caption).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(
      .quaternary, in: RoundedRectangle(cornerRadius: 12))
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 15) {
        if let w = stats.current {
          HStack {
            metric(
              "Used this cycle", w.remaining.map { "\(100-$0)%" } ?? "—",
              "Across the shared allowance")
            metric(
              "Observed idle time", duration(w.idleMinutes),
              "Out of " + duration(Int(w.observed / 60)) + " monitored")
            metric(
              "Idle now", duration(Int(min(604800, max(0, m.safeIdle)) / 60)),
              "After launch or wake")
            metric("Average unused", average, "At observed weekly resets")
          }
        }
        advice
        if let h = m.plan.shortStats { ShortReport(history: h) }
        if let u = m.usage { Routine(plan: m.plan, u: u) }
        Text("Weekly allowance").font(.headline)
        if let w = stats.current { week(w, live: true) }
        ForEach(stats.previous, id: \.reset) { w in week(w, live: false) }
        Text(
          "Unused allowance is estimated from the final 30 minutes before reset. Earlier readings are marked incomplete. Remaining allowance has no fixed token equivalent."
        ).font(.caption).foregroundStyle(.secondary)
        Divider()
        tokens
      }.padding(.trailing, 8).padding(.bottom, 14)
    }
  }
  var average: String {
    let values = stats.previous.filter { $0.reliable }.compactMap { $0.remaining }
    return values.isEmpty ? "—" : "~\(values.reduce(0,+)/values.count)%"
  }
  func week(_ w: Week, live: Bool) -> some View {
    let valid = live || w.reliable
    let left = w.remaining ?? 0
    return HStack {
      Text(live ? "This cycle" : w.reset.formatted(.dateTime.month().day().year())).frame(
        width: 110, alignment: .leading)
      ProgressView(value: Double(valid ? 100 - left : 0), total: 100).tint(.teal)
      Text(
        valid
          ? "\(100-left)% used  ·  " + (live ? "\(left)% left" : "~\(left)% unused") : "Incomplete"
      ).frame(width: 165, alignment: .leading)
      Text(duration(w.idleMinutes) + " idle").frame(width: 100, alignment: .trailing)
      Text("\(w.attempts) runs").frame(width: 65, alignment: .trailing)
    }.font(.callout).monospacedDigit()
  }
  var advice: some View {
    VStack(alignment: .leading, spacing: 6) {
      if m.plan.automatic, let u = m.usage {
        let a = m.plan.strategy(u)
        Label(
          "Adaptive weekly schedule  ·  Final \(a.window) hours  ·  \(a.wait) idle minutes",
          systemImage: "clock.badge.checkmark"
        ).font(.headline)
        if m.plan.expectsShort && m.plan.useEarlyWindows {
          Text(
            "Also checks the last \(m.plan.leadMinutes) minutes of each five-hour window. Both budgets must fit."
          )
        }
        Text(
          a.why
            + ". Forecasting \(a.demand)% more usage before reset, plus your \(m.plan.reserve)% reserve."
        ).fixedSize(horizontal: false, vertical: true)
        Text(
          "\(stats.usable.count) qualifying weeks  ·  Updates with each reading. Adjust under Schedule."
        ).font(.caption).foregroundStyle(.secondary)
      } else {
        Label("Timing recommendation", systemImage: "clock.badge.checkmark").font(.headline)
        if let a = stats.suggest(m.plan) {
          HStack {
            Text("Final \(a.hours) hours  ·  Wait for \(a.idle) idle minutes").font(.title3.bold())
            Spacer()
            Button("Apply timing") {
              m.plan.horizon = a.hours
              m.plan.idle = a.idle
              m.save()
              m.refresh()
            }.disabled(m.plan.horizon == a.hours && m.plan.idle == a.idle)
          }
          Text(
            "Across \(a.weeks) cycles, about \(a.unused)% went unused on average. This timing fits at least \(a.slots) potential task slots per observed week. Your reserve and weekly cap stay unchanged."
          ).fixedSize(horizontal: false, vertical: true)
        } else {
          Text("Learning your routine  ·  \(stats.usable.count) qualifying weeks").bold()
          Text(
            "Timing advice needs two weeks with at least 12 hours monitored each, a reading near reset and enough idle time for a task. We compare 24–168 hours and 5–30 idle minutes."
          ).fixedSize(horizontal: false, vertical: true)
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(
      .teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
  }
  var tokens: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Account token activity").font(.headline)
      if stats.daily.isEmpty {
        Text("Waiting for daily token totals from Codex.").foregroundStyle(.secondary)
      } else {
        Text("Seven-day periods ending on the latest reported date. Missing days are excluded.")
          .font(.caption).foregroundStyle(.secondary)
        ForEach(tokenWeeks, id: \.label) { row in
          HStack {
            Text(row.label).frame(width: 200, alignment: .leading)
            ProgressView(
              value: Double(row.total),
              total: Double(max(1, tokenWeeks.map { $0.total }.max() ?? 1))
            ).tint(.teal)
            Text(row.total.formatted() + " tokens").monospacedDigit().frame(
              width: 170, alignment: .trailing)
            Text("\(row.days)/7 days").foregroundStyle(.secondary)
          }
        }
      }
    }
  }
  struct Row { let label: String, total: Int, days: Int }
  var tokenWeeks: [Row] {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyyy-MM-dd"
    guard let last = f.date(from: stats.daily.keys.max() ?? "") else { return [] }
    return (0..<12).compactMap { n in
      let dates = (0..<7).map {
        f.string(from: last.addingTimeInterval(-86400 * Double(7 * n + $0)))
      }
      let values = dates.compactMap { stats.daily[$0] }
      if values.isEmpty { return nil }
      return Row(label: dates[6] + " – " + dates[0], total: values.reduce(0, +), days: values.count)
    }
  }
}
struct BoostPanel: View {
  @ObservedObject var m: Model
  @Binding var editing: Job?
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Label("Local Codex schedules", systemImage: "calendar").font(.headline)
          Spacer()
          Button("Rescan") { m.schedules = Schedule.read() }
        }
        Text(
          "Codex keeps its normal schedule. A boost creates a separate follow-up draft using spare allowance. Choose the brief, priority, time limit and whether to repeat weekly. It cannot extend a live run or see its thread."
        ).fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary)
        if m.schedules.isEmpty {
          Text("No compatible schedules found in ~/.codex/automations.").padding()
        }
        ForEach(m.schedules) { schedule in
          let linked = m.plan.jobs.first {
            $0.source == schedule.id && (["Running", "Queued"].contains($0.state) || $0.weekly)
          }
          HStack {
            Image(systemName: "bolt.circle").font(.title).foregroundStyle(.teal)
            VStack(alignment: .leading, spacing: 5) {
              Text(schedule.name).bold()
              Text((schedule.active ? "Active" : "Paused") + "  ·  " + schedule.timing).font(
                .callout
              ).foregroundStyle(.secondary)
              if let j = linked {
                Text(
                  m.plan.eligible(j, m.schedules)
                    ? "Linked  ·  " + j.state + "  ·  " + ["Low", "Normal", "High"][j.priority - 1]
                      + " priority" : "On hold. Review the changed or paused source in Codex."
                ).font(.callout)
              }
            }
            Spacer()
            if let j = linked {
              if j.state == "Queued" {
                Button("Edit boost") { editing = j }.disabled(!m.plan.eligible(j, m.schedules))
              }
              if j.state != "Running" {
                Button("Unlink") {
                  if let index = m.plan.jobs.firstIndex(where: { $0.id == j.id }) {
                    if j.state == "Queued" {
                      m.plan.jobs.remove(at: index)
                    } else {
                      m.plan.jobs[index].weekly = false
                    }
                    m.save()
                  }
                }
              }
            } else {
              Button("Review boost") { editing = schedule.boost() }.disabled(!schedule.active)
            }
          }.padding(14).background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        }
        Text(
          "No schedule is linked by default. Completed drafts appear in History. Unlinking leaves the original automation intact."
        ).font(.caption).foregroundStyle(.secondary)
      }.padding(.trailing, 8)
    }
  }
}

struct Routine: View {
  let plan: Plan, u: Usage
  @State private var quiet = false
  var body: some View {
    let p = plan.pattern ?? Pattern()
    let model = Profile(p, plan.insights?.daily ?? [:], now: u.date)
    let unknown = max(0, 100 - u.left - p.other - p.mixed)
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("When you use your allowance").font(.headline)
        Spacer()
        Picker("", selection: $quiet) {
          Text("Usage").tag(false)
          Text("Mac idle").tag(true)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 170)
      }
      HStack {
        Text("This cycle").bold()
        Text("\(p.other)% outside runs  ·  \(p.mixed)% around runs  ·  \(unknown)% unclassified")
      }.font(.callout)
      Text(
        "These are percentage points of the weekly allowance. Other devices and Codex schedules can contribute."
      ).font(.caption).foregroundStyle(.secondary)
      HStack {
        Text("Local").frame(width: 40, alignment: .leading)
        ForEach(0..<8, id: \.self) { h in
          Text(String(format: "%02d:00", 3 * h)).frame(maxWidth: .infinity, alignment: .leading)
        }
        Text("Tokens/day").frame(width: 85, alignment: .trailing)
      }.font(.caption).foregroundStyle(.secondary)
      ForEach(0..<7, id: \.self) { d in
        HStack(spacing: 6) {
          Text(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][d]).frame(
            width: 40, alignment: .leading)
          ForEach(0..<24, id: \.self) { h in
            let b = model.week[d * 24 + h]
            let sample = quiet ? b.tracked : b.coverage
            let value = quiet ? b.quiet / max(1, sample) : b.points * 3600 / max(1, sample)
            let strength = quiet ? value : value / 2
            RoundedRectangle(cornerRadius: 3)
              .fill(
                sample < 60
                  ? Color.secondary.opacity(0.1)
                  : Color.teal.opacity(0.22 + 0.78 * min(1, strength))
              )
              .frame(height: 16)
              .help(
                String(format: "%02d:00  ·  ", h)
                  + (sample < 60
                    ? "No data"
                    : String(format: "%.0f min observed  ·  ", sample / 60)
                      + (quiet
                        ? String(format: "%.0f%% idle", value * 100)
                        : String(format: "%.2f allowance points/hour", value)))
              )
          }
          Text(model.days[d] == 0 ? "—" : Int(model.dayTokens[d]).formatted()).frame(
            width: 85, alignment: .trailing
          ).monospacedDigit()
        }.font(.caption)
      }
      Text(
        "Darker teal shows higher " + (quiet ? "idle share" : "use per observed hour")
          + " over eight weeks. Gray means insufficient data. Hover for details. Token averages use up to 84 reported days."
      ).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}

struct FiveHourBar: View {
  let plan: Plan, sample: Usage, limit: AllowanceWindow, time: Date
  var body: some View {
    let mins = max(0, Int(limit.reset.timeIntervalSince(time) / 60))
    return HStack(spacing: 18) {
      VStack(alignment: .leading, spacing: 4) {
        Text("FIVE-HOUR ALLOWANCE").font(.caption.bold()).tracking(1)
        Text("\(limit.left)% left").font(.title3.bold())
      }
      VStack(alignment: .leading, spacing: 5) {
        ProgressView(value: Double(limit.left), total: 100).tint(.teal)
        Text(
          "Resets at " + limit.reset.formatted(date: .omitted, time: .shortened)
            + "  ·  \(mins/60)h \(mins%60)m left"
        ).monospacedDigit().font(.callout)
      }
      VStack(alignment: .trailing, spacing: 4) {
        Text("\(plan.fiveAvailable(sample))% available for tasks").bold()
        Text(
          "\((plan.shortStats ?? WindowHistory()).demand(sample))% forecast  +  \(plan.fiveReserve)% reserve"
        ).font(.callout)
      }
    }.padding(.vertical, 12).padding(.horizontal, 18).background(
      .teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
  }
}

struct ShortSettings: View {
  @ObservedObject var m: Model
  var body: some View {
    Section("Five-hour limit") {
      Toggle(
        "Allow tasks before a five-hour reset outside the weekly window",
        isOn: Binding(
          get: { m.plan.useEarlyWindows },
          set: {
            m.plan.earlyWindows = $0
            m.save()
            m.refresh()
          }))
      if m.plan.useEarlyWindows {
        Stepper(
          "Check for spare capacity in the last \(m.plan.leadMinutes) minutes",
          value: Binding(
            get: { m.plan.leadMinutes },
            set: {
              m.plan.shortLead = $0
              m.save()
              m.refresh()
            }), in: 15...180, step: 15)
      }
      Stepper(
        "Protect \(m.plan.fiveReserve)% of the five-hour allowance",
        value: Binding(
          get: { m.plan.fiveReserve },
          set: {
            m.plan.shortReserve = $0
            m.save()
            m.refresh()
          }), in: 5...80, step: 5)
      Text(
        "Tasks must fit both allowances. A five-hour reset never restores weekly capacity or attempts."
      ).foregroundStyle(.secondary)
    }
  }
}

struct ShortReport: View {
  let history: WindowHistory
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Recent five-hour windows").font(.headline)
      if history.endings.isEmpty {
        Text("The first estimate will appear after an observed reset.").foregroundStyle(.secondary)
      }
      ForEach(Array(history.endings.prefix(6)), id: \.reset) { s in
        let complete = s.reset.timeIntervalSince(s.date) <= 600
        HStack {
          Text(s.reset.formatted(date: .abbreviated, time: .shortened)).frame(
            width: 190, alignment: .leading)
          ProgressView(value: complete ? Double(100 - s.left) : 0, total: 100).tint(.teal)
          Text(complete ? "\(100-s.left)% used  ·  ~\(s.left)% unused" : "Incomplete").frame(
            width: 185, alignment: .trailing)
        }
      }
      Text(
        "Estimates use readings from the final ten minutes. Unused five-hour capacity overlaps the weekly allowance."
      ).font(.caption).foregroundStyle(.secondary)
    }
  }
}
