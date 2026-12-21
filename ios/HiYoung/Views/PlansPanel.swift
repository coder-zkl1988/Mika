import SwiftUI

struct PlansPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var editing: PlanItem?
    @State private var creating = false
    @State private var historyPlan: PlanItem?

    private var activePlans: [PlanItem] { app.workspace.plans.filter(\.enabled) }
    private var inactivePlans: [PlanItem] { app.workspace.plans.filter { !$0.enabled } }

    var body: some View {
        let _ = appLanguage
        List {
            if !activePlans.isEmpty {
                if let warning = app.planReminderError {
                    Label(warning, systemImage: "bell.slash").font(.footnote)
                        .accessibilityIdentifier("plans.reminderWarning")
                }
                Section(L10n.text("进行中", "進行中", "Active")) {
                    ForEach(activePlans) { plan in
                        planRow(plan)
                    }
                }
            }
            if !inactivePlans.isEmpty {
                Section(L10n.text("已停用", "已停用", "Disabled")) {
                    ForEach(inactivePlans) { plan in
                        planRow(plan)
                    }
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text(L10n.text(
                    "iOS 端通过本地通知按计划提醒，点按通知或行内「立即运行」即可在对话中执行。",
                    "iOS 端透過本機通知按計畫提醒，點按通知或行內「立即執行」即可在對話中執行。",
                    "On iOS, plans schedule local notifications. Tap a notification or “Run now” to execute in chat."
                ))
            }
        }
        .overlay {
            if app.workspace.plans.isEmpty {
                ContentUnavailableView(
                    L10n.text("暂无定时计划", "暫無定時計畫", "No scheduled plans"),
                    systemImage: "clock",
                    description: Text(L10n.text("点击右上角 + 创建每天或每周自动提醒的任务。", "點擊右上角 + 建立每天或每週自動提醒的任務。", "Tap + to schedule daily, weekly, or one-time task reminders."))
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(L10n.text("新建计划", "新增計畫", "New plan"))
            }
        }
        .sheet(isPresented: $creating) {
            PlanEditorSheet(plan: PlanItem(title: "", prompt: "")) { saved in
                app.savePlan(saved)
                creating = false
            } onCancel: { creating = false }
        }
        .sheet(item: $editing) { item in
            PlanEditorSheet(plan: item) { saved in
                app.savePlan(saved)
                editing = nil
            } onCancel: { editing = nil }
        }
        .sheet(item: $historyPlan) { item in
            PlanRunsSheet(plan: item)
        }
    }

    private func planRow(_ plan: PlanItem) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(plan.title).font(.body.weight(.medium))
                Text(plan.scheduleSummary).font(.caption).foregroundStyle(.secondary)
                if let last = plan.lastRunAt {
                    Text(L10n.text("上次：\(last.formatted(date: .abbreviated, time: .shortened))", "上次：\(last.formatted(date: .abbreviated, time: .shortened))", "Last: \(last.formatted(date: .abbreviated, time: .shortened))"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { editing = plan }

            Toggle("", isOn: Binding(
                get: { plan.enabled },
                set: { _ in app.togglePlan(id: plan.id) }
            ))
            .labelsHidden()
        }
        .contextMenu {
            Button(L10n.text("立即运行", "立即執行", "Run now"), systemImage: "play") { app.runPlanNow(plan) }
            Button(L10n.text("编辑", "編輯", "Edit"), systemImage: "pencil") { editing = plan }
            Button(L10n.text("复制一份", "複製一份", "Duplicate"), systemImage: "doc.on.doc") { app.copyPlan(plan) }
            if !plan.runs.isEmpty {
                Button(L10n.text("执行记录", "執行記錄", "Run history"), systemImage: "list.bullet") { historyPlan = plan }
            }
            Button(L10n.text("删除", "刪除", "Delete"), systemImage: "trash", role: .destructive) { app.deletePlan(id: plan.id) }
        }
        .swipeActions {
            Button(L10n.text("删除", "刪除", "Delete"), role: .destructive) { app.deletePlan(id: plan.id) }
            Button(L10n.text("运行", "執行", "Run")) { app.runPlanNow(plan) }.tint(.blue)
        }
    }
}

private struct PlanEditorSheet: View {
    @State var plan: PlanItem
    let onSave: (PlanItem) -> Void
    let onCancel: () -> Void

    @State private var timeDate: Date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.text("任务内容", "任務內容", "Task")) {
                    TextField(L10n.text("标题", "標題", "Title"), text: $plan.title)
                    TextField(L10n.text("到点时让新氧豌豆做什么…", "到點時讓新氧豌豆做什麼…", "Prompt to run when triggered…"), text: $plan.prompt, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section(L10n.text("时间安排", "時間安排", "Schedule")) {
                    Picker(L10n.text("频率", "頻率", "Frequency"), selection: $plan.schedule) {
                        ForEach(PlanSchedule.allCases, id: \.self) { s in
                            Text(s.label).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)

                    if plan.schedule == .once {
                        DatePicker(L10n.text("日期与时间", "日期與時間", "Date & time"), selection: $plan.onceDate, in: Date()...)
                    } else {
                        if plan.schedule == .weekly {
                            Picker(L10n.text("星期", "星期", "Weekday"), selection: $plan.weekday) {
                                let symbols = Calendar.current.weekdaySymbols
                                ForEach(1...symbols.count, id: \.self) { idx in
                                    Text(symbols[idx - 1]).tag(idx)
                                }
                            }
                        }
                        DatePicker(L10n.text("时间", "時間", "Time"), selection: $timeDate, displayedComponents: .hourAndMinute)
                            .onChange(of: timeDate) {
                                let comps = Calendar.current.dateComponents([.hour, .minute], from: timeDate)
                                plan.hour = comps.hour ?? 9
                                plan.minute = comps.minute ?? 0
                            }
                    }
                    Toggle(L10n.text("启用", "啟用", "Enabled"), isOn: $plan.enabled)
                }
            }
            .navigationTitle(plan.title.isEmpty ? L10n.text("新建计划", "新增計畫", "New Plan") : plan.title)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                var comps = DateComponents()
                comps.hour = plan.hour
                comps.minute = plan.minute
                timeDate = Calendar.current.date(from: comps) ?? Date()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("保存", "儲存", "Save")) {
                        var final = plan
                        final.title = final.title.trimmed
                        final.prompt = final.prompt.trimmed
                        onSave(final)
                    }
                    .disabled(plan.title.trimmed.isEmpty || plan.prompt.trimmed.isEmpty)
                }
            }
        }
    }
}

private struct PlanRunsSheet: View {
    @Environment(AppStore.self) private var app
    @Environment(\.dismiss) private var dismiss
    let plan: PlanItem

    var body: some View {
        NavigationStack {
            List(plan.runs) { run in
                Button {
                    app.open(run.conversationID)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(run.ranAt.formatted(date: .abbreviated, time: .shortened)).font(.subheadline.weight(.medium))
                        Text(run.note).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(plan.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("完成", "完成", "Done")) { dismiss() }
                }
            }
        }
    }
}
