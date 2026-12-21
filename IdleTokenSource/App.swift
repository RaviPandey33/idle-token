import SwiftUI

@main struct Pilot: App {
  @StateObject var m = Model()
  @Environment(\.openWindow) var open
  var body: some Scene {
    Window("Idle Token", id: "main") { Dashboard(m: m).frame(minWidth: 840, minHeight: 670) }
      .defaultSize(width: 960, height: 780).windowStyle(.hiddenTitleBar)
    MenuBarExtra {
      Text(m.status)
      Button("Show Idle Token") {
        open(id: "main")
        NSApp.activate(ignoringOtherApps: true)
      }
      Button(m.plan.enabled ? "Pause automation" : "Enable automation") { m.toggle() }.disabled(
        m.broken || (!m.plan.enabled && m.usage == nil))
      Link(
        "Releases and updates",
        destination: URL(string: "https://github.com/RaviPandey33/idle-token/releases/latest")!)
      Button("Quit") {
        m.stop("Quit")
        NSApp.terminate(nil)
      }
    } label: {
      Label(m.usage.map { "\($0.left)%" } ?? "Idle Token", systemImage: "hourglass").labelStyle(
        .titleAndIcon)
    }
  }
}
struct Dashboard: View {
  @ObservedObject var m: Model
  @State var tab = 0
  @State var editing: Job?
  @State var detail: Job?
  let mint = Color(red: 0.42, green: 0.95, blue: 0.78)
  var body: some View {
    VStack(spacing: 16) {
      HStack {
        Image(systemName: "hourglass").font(.title2).foregroundStyle(mint).padding(9).background(
          Color(red: 0.07, green: 0.19, blue: 0.22), in: RoundedRectangle(cornerRadius: 11))
        VStack(alignment: .leading) {
          Text("Idle Token").font(.title2.bold())
          Text("Open source  ·  v0.5").font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button {
          m.refresh()
        } label: {
          Image(systemName: "arrow.clockwise")
        }.disabled(m.busy).help("Refresh usage")
        Button(m.plan.enabled ? "Pause automation" : "Enable automation") { m.toggle() }.disabled(
          m.broken || (!m.plan.enabled && m.usage == nil)
        ).controlSize(.large)
      }
      HStack(spacing: 26) {
        ZStack {
          Circle().stroke(.white.opacity(0.14), lineWidth: 9)
          Circle().trim(from: 0, to: CGFloat(m.usage?.left ?? 0) / 100).stroke(
            mint, style: StrokeStyle(lineWidth: 9, lineCap: .round)
          ).rotationEffect(.degrees(-90))
          VStack {
            Text(m.usage.map { "\($0.left)%" } ?? "–").font(
              .system(size: 29, weight: .bold, design: .rounded))
            Text("left").foregroundStyle(mint)
          }
        }.frame(width: 112, height: 112)
        VStack(alignment: .leading, spacing: 9) {
          Text("WEEKLY ALLOWANCE").tracking(1.6).font(.caption.bold()).foregroundStyle(mint)
          Text(
            m.usage.map {
              "Resets " + $0.reset.formatted(.dateTime.weekday().day().month().hour().minute())
            } ?? "Checking weekly limit"
          ).font(.title2.bold())
          if let u = m.usage {
            let mins = max(0, Int(u.reset.timeIntervalSince(m.checkingTime) / 60))
            Text("\(mins/1440)d \(mins/60%24)h \(mins%60)m remaining").monospacedDigit()
              .foregroundStyle(.white.opacity(0.8))
          }
          Text(m.status).foregroundStyle(mint).fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        VStack(alignment: .leading, spacing: 8) {
          Text(m.usage?.short == nil ? "Available for tasks" : "Weekly room for tasks").help(
            "Remaining allowance minus expected usage and your reserve. This estimate cannot guarantee a spending limit."
          ).foregroundStyle(.white.opacity(0.8))
          Text(m.usage.map { "\(m.plan.available($0))%" } ?? "–").font(.largeTitle.bold())
            .foregroundStyle(mint)
          if let u = m.usage {
            Text("\(m.plan.forecast(u))% forecast  +  \(m.plan.reserve)% reserve").font(.callout)
          }
          Text("\(m.plan.runs) of \(m.plan.cap) attempts used").font(.caption).foregroundStyle(
            .white.opacity(0.8))
        }
      }.padding(20).foregroundStyle(.white).background(
        LinearGradient(
          colors: [
            Color(red: 0.05, green: 0.13, blue: 0.2), Color(red: 0.07, green: 0.26, blue: 0.27),
          ], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 19))
      if let u = m.usage, let limit = u.short {
        FiveHourBar(plan: m.plan, sample: u, limit: limit, time: m.checkingTime)
      }
      HStack {
        Picker("", selection: $tab) {
          Text("Task queue").tag(0)
          Text("History").tag(1)
          Text("Analytics").tag(3)
          Text("Codex boosts").tag(4)
          Text("Schedule").tag(2)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 550)
        Spacer()
        Button {
          editing = Job()
        } label: {
          Label("New task", systemImage: "plus")
        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(m.broken)
      }
      if tab == 2 {
        settings
      } else if tab == 3 {
        AnalyticsPanel(m: m)
      } else if tab == 4 {
        BoostPanel(m: m, editing: $editing)
      } else {
        tasks
      }
      Divider()
      HStack {
        Image(systemName: "desktopcomputer")
        Text("Keep your Mac awake. Idle Token stays in the menu bar when the window closes.")
        Spacer()
        if let u = m.usage { Text("Checked " + u.date.formatted(date: .omitted, time: .shortened)) }
      }.foregroundStyle(.secondary).font(.caption)
    }.padding(28).sheet(item: $editing) { job in Editor(m: m, j: job) }
      .sheet(item: $detail) { j in
        VStack(alignment: .leading) {
          Text(j.state).font(.title.bold())
          ScrollView {
            Text(
              j.prompt + "\n\n"
                + (j.result.isEmpty
                  ? "No draft was saved. Check your Codex connection and queue this task again when ready."
                  : j.result)
            ).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
          }
          HStack {
            Button("Copy draft") {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(j.result, forType: .string)
            }.disabled(j.result.isEmpty)
            Spacer()
            Button("Close") { detail = nil }.keyboardShortcut(.defaultAction)
          }
        }.padding(25).frame(width: 620, height: 470)
      }
  }
  var settings: some View {
    Form {
      Toggle(
        "Adaptive scheduling",
        isOn: Binding(
          get: { m.plan.automatic },
          set: {
            m.plan.adaptive = $0
            m.save()
            m.refresh()
          }))
      if m.plan.automatic, let u = m.usage {
        let a = m.plan.strategy(u)
        Text("Weekly window · Final \(a.window) hours  ·  \(a.wait) idle minutes  ·  \(a.why)")
          .foregroundStyle(.secondary)
      }
      Stepper(
        "Protect \(m.plan.reserve)% of weekly usage", value: $m.plan.reserve, in: 5...80, step: 5)
      if !m.plan.automatic {
        Stepper(
          "Start in the last \(m.plan.horizon) hours", value: $m.plan.horizon, in: 6...168, step: 6)
        Stepper(
          "Wait for \(m.plan.idle) minutes of inactivity", value: $m.plan.idle, in: 5...120, step: 5
        )
      }
      if m.plan.expectsShort { ShortSettings(m: m) }
      Stepper("Allow up to \(m.plan.cap) attempts per week", value: $m.plan.cap, in: 1...100)
      Text(
        "Adaptive mode changes timing with your usage and idle patterns. Turn it off to restore your manual timing. A task can exceed the reserve. Paid credit balances block new runs."
      ).foregroundStyle(.secondary)
    }.formStyle(.grouped).onChange(of: [m.plan.reserve, m.plan.horizon, m.plan.idle, m.plan.cap]) {
      _, _ in
      m.save()
      m.refresh()
    }
  }
  var tasks: some View {
    let rows = m.plan.jobs.filter { (["Queued", "Running"].contains($0.state)) == (tab == 0) }
      .sorted {
        tab == 0
          ? $0.priority > $1.priority
          : ($0.finished ?? .distantPast) > ($1.finished ?? .distantPast)
      }
    return ScrollView {
      if rows.isEmpty {
        VStack(spacing: 11) {
          Image(systemName: tab == 0 ? "square.and.pencil" : "clock").font(.largeTitle)
            .foregroundStyle(.teal)
          Text(tab == 0 ? "What should run while you’re away?" : "No runs yet").font(.title3.bold())
          Text(
            tab == 0
              ? "Queue a writing or planning task with all the context it needs."
              : "Drafts and interrupted tasks will appear here."
          ).foregroundStyle(.secondary)
          if tab == 0 {
            Button("Try a sample prompt") {
              editing = Job(
                prompt:
                  "Draft a five-question customer interview guide for a school administrator evaluating a new learning platform."
              )
            }
          }
        }.frame(maxWidth: .infinity).padding(.top, 38)
      }
      ForEach(rows) { j in
        HStack {
          VStack(alignment: .leading, spacing: 6) {
            Text(j.sourceName.map { "Boost · " + $0 } ?? j.prompt).lineLimit(2).font(
              .body.weight(.medium))
            Text(
              "\(tab==0 && !m.plan.eligible(j,m.schedules) ? "On hold" : j.state)  ·  \(["Low","Normal","High"][j.priority-1]) priority  ·  \(j.minutes) min max"
                + (j.weekly ? "  ·  Weekly" : "")
            ).foregroundStyle(.secondary)
          }
          Spacer()
          if j.state != "Running" {
            if tab == 1 { Button("View") { detail = j } }
            Button(tab == 0 ? "Edit" : "Queue again") {
              editing =
                tab == 0
                ? j
                : Job(
                  prompt: j.prompt, priority: j.priority, minutes: j.minutes, source: j.source,
                  sourceName: j.sourceName, original: j.original)
            }.disabled(
              j.source != nil
                && (j.weekly && tab == 1
                  || m.plan.jobs.contains { other in
                    other.id != j.id && other.source == j.source
                      && (other.weekly || ["Queued", "Running"].contains(other.state))
                  })
            )
            if j.weekly && tab == 1 {
              Button("Stop repeat") {
                if let i = m.plan.jobs.firstIndex(where: { $0.id == j.id }) {
                  m.plan.jobs[i].weekly = false
                  m.save()
                }
              }
            }
            if tab == 0 {
              Button("Remove") {
                m.plan.jobs.removeAll { $0.id == j.id && $0.state == "Queued" }
                m.save()
                if m.plan.enabled { m.refresh() }
              }
            }
          }
        }.padding(.vertical, 10)
        Divider()
      }
    }.frame(maxHeight: .infinity)
  }
}
struct Editor: View {
  @ObservedObject var m: Model
  @State var j: Job
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(j.sourceName.map { "Boost · " + $0 } ?? "Draft task").font(.title.bold())
      Text(
        j.source == nil
          ? "Include the full brief. Tasks go to Codex when automation runs."
          : "Review before saving. This sends the brief below to Codex for a separate draft. It cannot access the original thread, change files or contact anyone."
      ).foregroundStyle(.secondary)
      TextEditor(text: $j.prompt).font(.body).padding(8).background(
        .background, in: RoundedRectangle(cornerRadius: 8))
      Picker("Priority", selection: $j.priority) {
        Text("Low").tag(1)
        Text("Normal").tag(2)
        Text("High").tag(3)
      }.pickerStyle(.segmented)
      Stepper("Time limit of \(j.minutes) minutes", value: $j.minutes, in: 5...30, step: 5)
      Toggle("Repeat after each successful week", isOn: $j.weekly)
      HStack {
        Button("Cancel") { dismiss() }
        Spacer()
        Text("\(j.prompt.utf8.count) / 24000 bytes").foregroundStyle(.secondary)
        Button("Save task") {
          if let i = m.plan.jobs.firstIndex(where: { $0.id == j.id }) {
            if m.plan.jobs[i].state == "Queued" { m.plan.jobs[i] = j }
          } else {
            m.plan.jobs.append(j)
          }
          m.save()
          if m.plan.enabled { m.refresh() }
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(
          j.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || j.prompt.utf8.count > 24000 || (j.source != nil && !m.plan.eligible(j, m.schedules)))
      }
    }.padding(24).frame(width: 520, height: 440)
  }
}
