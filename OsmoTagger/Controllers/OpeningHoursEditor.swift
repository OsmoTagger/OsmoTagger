import SwiftUI

struct OpeningHoursEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: OpeningHoursDraft
    @State private var showReplacement = false
    @State private var error: String?
    let examples: [String]
    let save: (String) throws -> Void

    init(value: String, isNew: Bool, examples: [String], save: @escaping (String) throws -> Void) {
        _draft = State(initialValue: OpeningHoursDraft(value, isNew: isNew))
        self.examples = examples
        self.save = save
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("Edit opening hours", selection: mode) {
                    Text("Schedule").tag(false)
                    Text("OSM text").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                if let issue = draft.issue {
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .font(.footnote.weight(.medium))
                        .foregroundColor(.red)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)
                }
                Form {
                    if draft.isText {
                        source
                    } else if draft.week.groups.isEmpty {
                        starters
                    } else {
                        schedule
                    }
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Opening hours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try save(draft.value)
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                    .disabled(!draft.canSave)
                    .accessibilityIdentifier("hours.save")
                }
            }
        }
        .navigationViewStyle(.stack)
        .interactiveDismissDisabled(draft.value != draft.original)
        .alert("Replace the OSM text?", isPresented: $showReplacement) {
            Button("Cancel", role: .cancel) {}
            Button("Start over", role: .destructive) { _ = draft.showSchedule(replacing: true) }
        } message: {
            Text("This rule can only be edited as text. Starting a weekly schedule clears it in this editor. The original tag stays unchanged until you save.")
        }
        .alert("Opening hours", isPresented: Binding(get: { error != nil }, set: { _ in error = nil })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private var mode: Binding<Bool> {
        Binding(get: { draft.isText }, set: { text in
            if text == draft.isText { return }
            if text {
                if let issue = draft.week.issue { error = issue }
                else { draft.showText() }
            } else if !draft.showSchedule() {
                showReplacement = true
            }
        })
    }

    private var starters: some View {
        Section {
            starter("Weekdays", "calendar", "Mo–Fr  09:00–18:00", .init(days: WeeklyHours.weekdays))
            starter("Every day", "clock", "Mo–Su  09:00–21:00",
                    .init(days: WeeklyHours.allDays, periods: [.init(start: 540, end: 1260)]))
            starter("Open 24/7", "clock.arrow.circlepath", "All day, every day", .init(days: WeeklyHours.allDays, kind: .allDay))
            starter("Choose days", "calendar.badge.plus", "Set a custom schedule", .init(days: []))
        } header: {
            Text("Start with a schedule")
        } footer: {
            Text("Adjust the days, hours and breaks before saving. Use the local time at the place.")
        }
    }

    private func starter(_ title: String, _ symbol: String, _ detail: String, _ group: WeeklyHours.Group) -> some View {
        Button {
            draft.week.groups = [group]
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title2).frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).foregroundColor(.primary)
                    Text(detail).font(.subheadline).foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var schedule: some View {
        ForEach($draft.week.groups) { $group in
            HoursGroupEditor(group: $group, available: draft.week.unusedDays) { [id = group.id] in
                draft.week.groups.removeAll { $0.id == id }
            }
        }
        Section {
            if !draft.week.unusedDays.isEmpty && !draft.week.groups.contains(where: { $0.days.isEmpty }) {
                Button {
                    draft.week.groups.append(.init(days: draft.week.unusedDays))
                } label: {
                    Label("Add hours for " + WeeklyHours.selector(draft.week.unusedDays), systemImage: "plus.circle")
                }
            }
            Toggle("Closed on public holidays", isOn: $draft.week.holidaysClosed)
        } footer: {
            if draft.week.unusedDays.isEmpty {
                Text("Deselect a day to give it different hours.")
            } else {
                Text("Unselected days have no opening periods of their own.")
            }
        }
        if draft.week.issue == nil {
            Section {
                Text(draft.value).font(.system(.body, design: .monospaced))
                    .textSelection(.enabled).accessibilityIdentifier("hours.preview")
            } header: {
                Text("opening_hours").textCase(nil)
            }
        }
    }

    private var source: some View {
        Section {
            TextEditor(text: $draft.raw)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 128)
                .accessibilityLabel("OSM opening hours")
            if !examples.isEmpty {
                Menu {
                    ForEach(examples, id: \.self) { example in
                        Button(example) { draft.raw = example }
                    }
                } label: {
                    Label("Use an example", systemImage: "list.bullet")
                }
            }
        } header: {
            Text("opening_hours").textCase(nil)
        } footer: {
            if WeeklyHours.parse(draft.raw) == nil {
                Text("This expression needs text editing. Check the OSM syntax before saving. The text will be saved as entered.")
            } else {
                Text("Switch to Schedule to adjust these hours visually.")
            }
        }
    }
}

private struct HoursGroupEditor: View {
    @Binding var group: WeeklyHours.Group
    let available: Set<Int>
    let remove: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    var body: some View {
        Section {
            let columns = typeSize.isAccessibilitySize ? 3 : 7
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: 2) {
                ForEach(WeeklyHours.days.indices, id: \.self) { day in
                    dayButton(day)
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4))
            Picker("Hours", selection: $group.kind) {
                Text("Hours").tag(WeeklyHours.Group.Kind.timed)
                Text("All day").tag(WeeklyHours.Group.Kind.allDay)
                Text("Closed").tag(WeeklyHours.Group.Kind.closed)
            }
            .pickerStyle(.segmented)
            if group.kind == .timed {
                ForEach($group.periods) { $period in
                    HoursPeriodEditor(period: $period, canRemove: group.periods.count > 1) { [id = period.id] in
                        group.periods.removeAll { $0.id == id }
                    }
                }
                if group.breakIndex != nil {
                    Button { group.addBreak() } label: {
                        Label("Add a break", systemImage: "plus.circle")
                    }
                }
            }
        } header: {
            HStack {
                Text(group.days.isEmpty ? "Select days" : WeeklyHours.selector(group.days))
                    .textCase(nil)
                Spacer()
                Button(role: .destructive, action: remove) {
                    Image(systemName: "trash").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Remove hours for " + WeeklyHours.selector(group.days))
            }
        }
    }

    private func dayButton(_ day: Int) -> some View {
        let selected = group.days.contains(day)
        return Button {
            if selected { group.days.remove(day) }
            else { group.days.insert(day) }
        } label: {
            Text(WeeklyHours.days[day])
                .font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundColor(selected ? .white : .primary)
                .background(selected ? Color.accentColor : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!selected && !available.contains(day))
        .accessibilityLabel(names[day])
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct HoursPeriodEditor: View {
    @Binding var period: WeeklyHours.Period
    let canRemove: Bool
    let remove: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if typeSize.isAccessibilitySize {
                time("Opens", minutes: $period.start)
                time("Closes", minutes: $period.end, closing: true)
                if canRemove { Button("Remove period", role: .destructive, action: remove) }
            } else {
                HStack(spacing: 4) {
                    time("Opens", minutes: $period.start).labelsHidden()
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.right").font(.footnote).foregroundColor(.secondary)
                    Spacer(minLength: 0)
                    time("Closes", minutes: $period.end, closing: true).labelsHidden()
                    if canRemove {
                        Button(role: .destructive, action: remove) {
                            Image(systemName: "minus.circle").frame(width: 44, height: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove period")
                    }
                }
            }
            if period.overnight {
                Label("Closes the next day", systemImage: "moon").font(.footnote).foregroundColor(.secondary)
            } else if period.end == 1440 {
                Text("Closes at midnight (24:00)").font(.footnote).foregroundColor(.secondary)
            }
        }
    }

    // DatePicker requires a Date. Use a fixed UTC day solely to represent wall
    // minutes, including times that don't exist on the device's DST change day.
    private func time(_ title: String, minutes: Binding<Int>, closing: Bool = false) -> some View {
        let value = Binding<Date>(get: {
            Date(timeIntervalSinceReferenceDate: Double(minutes.wrappedValue % 1440) * 60)
        }, set: { date in
            let minute = (Int(date.timeIntervalSinceReferenceDate / 60) % 1440 + 1440) % 1440
            minutes.wrappedValue = closing && minute == 0 ? 1440 : minute
        })
        return DatePicker(title, selection: value, displayedComponents: .hourAndMinute)
            .datePickerStyle(.compact)
            .environment(\.timeZone, TimeZone(secondsFromGMT: 0)!)
            .environment(\.locale, Locale(identifier: "en_GB"))
            .accessibilityLabel(title)
    }
}
