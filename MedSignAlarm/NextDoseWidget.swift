//
//  NextDoseWidget.swift
//  MedSignAlarm
//
//  Widget: the next dose on the Home Screen, in pictures (like the app).
//  - Small: the next pill — its time, and a white card with meal → pills and the "When" in words.
//  - Medium: the box photo beside the time, today's time-of-day icons, meal → pills, and a ✓.
//  - Large: the time, the box photo, meal → pills, and a tile for each of the medicine's doses today.
//  Colour follows the dose's time of day: bright in the morning, yellow at midday, blue from the evening.
//

import AlarmKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// Small: always the top priority (the dose due soonest). No setup.
struct NextDoseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetStore.nextDoseKind, provider: NextDoseProvider()) { entry in
            NextDoseWidgetView(entry: entry)
        }
        .configurationDisplayName(Text("Next dose", comment: "Widget gallery: name of the next-dose widget"))
        .description(Text("Shows your next medicine and when to take it.",
                          comment: "Widget gallery: description of the next-dose widget"))
        .supportedFamilies([.systemSmall])
    }
}

/// Medium and large: one medicine each (chosen in Edit Widget; "Next dose" by default).
/// Widgets can't be swiped inside, so to swipe between medicines people stack several of these
/// in a Smart Stack — one per medicine — and swipe up / down like any iPhone widget stack.
struct MedicineWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetStore.medicineKind, intent: SelectMedicineIntent.self,
                               provider: MedicineProvider()) { entry in
            NextDoseWidgetView(entry: entry)
        }
        .configurationDisplayName(Text("Medicine", comment: "Widget gallery: name of the one-medicine widget"))
        .description(Text("One medicine with its photo. Add one for each medicine and stack them to swipe between them.",
                          comment: "Widget gallery: description of the one-medicine widget"))
        .supportedFamilies([.systemMedium, .systemLarge])
        // Ask which medicine as soon as it's added, so each widget in a stack shows a different one.
        .promptsForUserConfiguration()
    }
}

// MARK: - Choosing the medicine (Edit Widget)

/// A medicine the widget can show, from the doses the app shared (so no database is needed).
struct MedicineEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Medicine"
    static let defaultQuery = MedicineQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct MedicineQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [MedicineEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    /// Every medicine with a dose time, in the order their doses come up.
    func suggestedEntities() async throws -> [MedicineEntity] {
        var seen = Set<UUID>()
        return WidgetStore.read().doses.compactMap { dose in
            guard seen.insert(dose.medicationID).inserted else { return nil }
            return MedicineEntity(id: dose.medicationID.uuidString, name: dose.name)
        }
    }
}

struct SelectMedicineIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose medicine"
    static let description = IntentDescription("Pick the medicine this widget shows.")

    /// Empty = whichever dose is due next.
    @Parameter(title: "Medicine") var medicine: MedicineEntity?
}

// MARK: - Timeline

struct NextDoseEntry: TimelineEntry {
    let date: Date
    let doses: [WidgetSnapshot.Dose]
    /// Chosen in Edit Widget; `nil` (or a medicine with nothing left) shows whichever dose is due next.
    var selectedMedicationID: UUID? = nil
}

/// Entries at now, each dose time and the next midnights, so the widget moves on by itself.
/// The app reloads it whenever a medicine or a taken dose changes.
private func doseEntries(selected: UUID?) -> [NextDoseEntry] {
    let doses = WidgetStore.read().doses
    let now = Date.now
    let calendar = Calendar.current
    var dates: Set<Date> = [now]
    for dose in doses where dose.time > now { dates.insert(dose.time) }
    // When a just-ticked dose's undo time is over, move on to the next dose.
    for dose in doses {
        if let takenAt = dose.takenAt, takenAt + WidgetSnapshot.undoWindow > now {
            dates.insert(takenAt + WidgetSnapshot.undoWindow)
        }
    }
    for offset in 1...WidgetSample.daysOfMidnights {
        if let midnight = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) {
            dates.insert(midnight)
        }
    }
    return dates.sorted().map { NextDoseEntry(date: $0, doses: doses, selectedMedicationID: selected) }
}

/// The widget gallery shows a sample until there's a medicine.
private func previewEntry(selected: UUID?, isPreview: Bool) -> NextDoseEntry {
    let doses = WidgetStore.read().doses
    return NextDoseEntry(date: .now, doses: doses.isEmpty && isPreview ? WidgetSample.doses() : doses,
                         selectedMedicationID: selected)
}

struct NextDoseProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextDoseEntry {
        NextDoseEntry(date: .now, doses: WidgetSample.doses())
    }

    func getSnapshot(in context: Context, completion: @escaping (NextDoseEntry) -> Void) {
        completion(previewEntry(selected: nil, isPreview: context.isPreview))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NextDoseEntry>) -> Void) {
        completion(Timeline(entries: doseEntries(selected: nil), policy: .atEnd))
    }
}

struct MedicineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NextDoseEntry {
        NextDoseEntry(date: .now, doses: WidgetSample.doses())
    }

    func snapshot(for configuration: SelectMedicineIntent, in context: Context) async -> NextDoseEntry {
        previewEntry(selected: configuration.selectedID, isPreview: context.isPreview)
    }

    func timeline(for configuration: SelectMedicineIntent, in context: Context) async -> Timeline<NextDoseEntry> {
        Timeline(entries: doseEntries(selected: configuration.selectedID), policy: .atEnd)
    }
}

private extension SelectMedicineIntent {
    var selectedID: UUID? { medicine.flatMap { UUID(uuidString: $0.id) } }
}

// MARK: - What to show

/// The dose the widget is about, worked out for the entry's moment.
struct NextDoseState {
    /// The medicine's earliest dose today that isn't taken (even if it's late); else its next one after today.
    let focus: WidgetSnapshot.Dose
    /// The focus medicine's doses on the focus dose's date, in time order.
    let dayDoses: [WidgetSnapshot.Dose]
    let isToday: Bool
    /// The moment this entry shows (the widget has an entry at every dose time, so this moves on by itself).
    let now: Date

    /// A dose can be ticked once its alarm time has come (and a taken one can be tapped to undo).
    func canTick(_ dose: WidgetSnapshot.Dose) -> Bool {
        dose.isTaken || dose.time <= now
    }

    /// The chosen medicine, or — if none is chosen or it has nothing left — the top priority.
    /// - Parameter nextOnly: only doses still to take (the small widget: always the next pill).
    init?(entry: NextDoseEntry, nextOnly: Bool = false, calendar: Calendar = .current) {
        let order = nextOnly
            ? Self.nextDoses(in: entry.doses, at: entry.date, calendar: calendar)
            : Self.focusDoses(in: entry.doses, at: entry.date, calendar: calendar)
        guard let focus = order.first(where: { $0.medicationID == entry.selectedMedicationID }) ?? order.first else {
            return nil
        }
        self.focus = focus
        dayDoses = entry.doses.filter {
            $0.medicationID == focus.medicationID && calendar.isDate($0.time, inSameDayAs: focus.time)
        }
        isToday = calendar.isDate(focus.time, inSameDayAs: entry.date)
        now = entry.date
        if isToday {
            dayLabel = nil
        } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: entry.date),
                  calendar.isDate(focus.time, inSameDayAs: tomorrow) {
            dayLabel = .tomorrow
        } else {
            dayLabel = .weekday
        }
    }

    /// Shown next to the time when the dose isn't today: "Tomorrow", or the weekday after that.
    enum DayLabel { case tomorrow, weekday }
    let dayLabel: DayLabel?

    /// Each medicine's focus dose — the order ‹ › go through:
    /// - A medicine with doses today shows today: its first dose not taken yet, or — when all of
    ///   today's are taken — its last one, with the tick, so the pill stays in sight as a reminder.
    /// - Otherwise its next dose after today.
    /// Doses still to take come first (soonest first), then medicines already done today.
    static func focusDoses(in doses: [WidgetSnapshot.Dose], at date: Date,
                           calendar: Calendar = .current) -> [WidgetSnapshot.Dose] {
        let todayEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        let byMedicine = Dictionary(grouping: doses, by: \.medicationID)
        let focus: [WidgetSnapshot.Dose] = byMedicine.values.compactMap { medicineDoses in
            // Doses are in time order.
            let today = medicineDoses.filter { calendar.isDate($0.time, inSameDayAs: date) }
            if !today.isEmpty {
                // A dose ticked in the last few minutes stays, so its ✓ can be tapped again to undo.
                return today.first { !$0.isTaken || isInUndoWindow($0, at: date) } ?? today.last
            }
            return medicineDoses.first { ($0.time >= todayEnd) && (!$0.isTaken || isInUndoWindow($0, at: date)) }
        }
        // Doses still to take (or just ticked) first; medicines done for today last.
        func rank(_ dose: WidgetSnapshot.Dose) -> Int { dose.isTaken && !isInUndoWindow(dose, at: date) ? 1 : 0 }
        return focus.sorted { (rank($0), $0.time, $0.name) < (rank($1), $1.time, $1.name) }
    }

    /// Each medicine's next dose not taken yet — today's first (even if late), else after today — soonest first.
    static func nextDoses(in doses: [WidgetSnapshot.Dose], at date: Date,
                          calendar: Calendar = .current) -> [WidgetSnapshot.Dose] {
        let todayStart = calendar.startOfDay(for: date)
        return Dictionary(grouping: doses, by: \.medicationID).values
            .compactMap { medicineDoses in medicineDoses.first { !$0.isTaken && $0.time >= todayStart } }
            .sorted { ($0.time, $0.name) < ($1.time, $1.name) }
    }

    private static func isInUndoWindow(_ dose: WidgetSnapshot.Dose, at date: Date) -> Bool {
        guard dose.isTaken, let takenAt = dose.takenAt else { return false }
        return date < takenAt + WidgetSnapshot.undoWindow
    }

    /// All of this medicine's doses today are taken (the widget shows it with a tick).
    var isDone: Bool { focus.isTaken }

    var focusIndex: Int { dayDoses.firstIndex(of: focus) ?? 0 }
    var previous: WidgetSnapshot.Dose? { focusIndex > 0 ? dayDoses[focusIndex - 1] : nil }
    var next: WidgetSnapshot.Dose? { focusIndex + 1 < dayDoses.count ? dayDoses[focusIndex + 1] : nil }
    var period: DayPeriod { DayPeriod(dose: focus) }
}

/// Part of the day for a dose: the same one the medicine's profile shows (sent by the app),
/// or from the hour (5–10 morning, 11–15 midday, 16–19 evening) when it's missing.
enum DayPeriod {
    case morning, midday, evening, night

    init(dose: WidgetSnapshot.Dose) {
        switch dose.timeOfDay {
        case "morning": self = .morning
        case "noon": self = .midday
        case "evening": self = .evening
        case "night": self = .night
        default: self = DayPeriod(time: dose.time)
        }
    }

    init(time: Date, calendar: Calendar = .current) {
        switch calendar.component(.hour, from: time) {
        case 5..<11: self = .morning
        case 11..<16: self = .midday
        case 16..<20: self = .evening
        default: self = .night
        }
    }

    var symbolName: String {
        switch self {
        case .morning: "sunrise"
        case .midday: "sun.max"
        case .evening: "sunset"
        case .night: "moon"
        }
    }

    /// Morning: bright. Midday: yellow. Evening and night: blue.
    var palette: WidgetPalette {
        switch self {
        case .morning: .morning
        case .midday: .midday
        case .evening, .night: .night
        }
    }
}

struct WidgetPalette {
    let background: Color
    let text: Color
    /// Circle behind the sun / moon symbol.
    let badge: Color
    let badgeSymbol: Color
    /// Dots and path for doses still to take.
    let pending: Color

    static let morning = WidgetPalette(background: Color(red: 0.89, green: 0.93, blue: 0.98),
                                       text: Color(red: 0.11, green: 0.12, blue: 0.16),
                                       badge: Color(red: 0.90, green: 0.78, blue: 0.49),
                                       badgeSymbol: Color(red: 0.11, green: 0.12, blue: 0.16),
                                       pending: Color(red: 0.70, green: 0.74, blue: 0.84))
    static let midday = WidgetPalette(background: Color(red: 0.90, green: 0.78, blue: 0.49),
                                      text: Color(red: 0.11, green: 0.12, blue: 0.16),
                                      badge: .white,
                                      badgeSymbol: Color(red: 0.11, green: 0.12, blue: 0.16),
                                      pending: Color(red: 0.45, green: 0.36, blue: 0.16))
    static let night = WidgetPalette(background: Color(red: 0.13, green: 0.19, blue: 0.48),
                                     text: .white,
                                     badge: Color(red: 0.79, green: 0.82, blue: 0.95),
                                     badgeSymbol: Color(red: 0.13, green: 0.19, blue: 0.48),
                                     pending: .white)
}

// MARK: - Views

struct NextDoseWidgetView: View {
    let entry: NextDoseEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let state = NextDoseState(entry: entry, nextOnly: family == .systemSmall) {
            let palette = state.period.palette
            Group {
                switch family {
                case .systemMedium: MediumDoseView(state: state, palette: palette)
                case .systemLarge: LargeDoseView(state: state, palette: palette)
                default: SmallDoseView(state: state, palette: palette)
                }
            }
            .foregroundStyle(palette.text)
            .containerBackground(palette.background, for: .widget)
            .accessibilityElement(children: .contain)
        } else {
            NoDosesView()
                .containerBackground(WidgetPalette.morning.background, for: .widget)
        }
    }
}

private struct SmallDoseView: View {
    let state: NextDoseState
    let palette: WidgetPalette

    /// Just the next pill's time and when to take it (before / after a meal, before sleep, empty stomach).
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DoseTime(dose: state.focus, dayLabel: state.dayLabel, size: WidgetLayout.smallTimeSize, isStacked: true)
            Spacer(minLength: 0)
            WhenCard(dose: state.focus)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// White card: the "When" steps in pictures (e.g. meal → pill, in the order to follow),
/// with the "When" option in words underneath — the same choice as in the app.
private struct WhenCard: View {
    let dose: WidgetSnapshot.Dose
    private var mealTiming: String { dose.mealTiming }

    var body: some View {
        VStack(spacing: 4) {
            MealSteps(dose: dose, pillWidth: WidgetLayout.whenPillWidth, iconSize: WidgetLayout.whenIconSize,
                      axis: .horizontal)
                .frame(height: WidgetLayout.whenIconSize)
            title
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, WidgetLayout.capsulePadding)
        .frame(maxWidth: .infinity)
        .background(.white, in: .rect(cornerRadius: WidgetLayout.tileCornerRadius))
        .accessibilityElement(children: .combine)
    }

    private var title: Text {
        switch mealTiming {
        case "beforeMeal": Text("Before meal", comment: "When option: take the medicine before eating")
        case "beforeSleep": Text("Before sleep", comment: "When option: take the medicine before going to sleep")
        case "emptyStomach": Text("Empty stomach", comment: "When option: take the medicine on an empty stomach")
        default: Text("After meal", comment: "When option: take the medicine after eating")
        }
    }
}

/// Medium: the framed box photo beside the dose info —
/// time of day, time and today's dots; meal → pills; and the ✓.
private struct MediumDoseView: View {
    let state: NextDoseState
    let palette: WidgetPalette

    var body: some View {
        HStack(spacing: WidgetLayout.mediumSpacing) {
            FramedBoxPhoto(medicationID: state.focus.medicationID)
                .aspectRatio(1, contentMode: .fit)
            // Three rows of the same height, so they line up with the top and bottom of the photo frame.
            VStack(spacing: WidgetLayout.mediumRowSpacing) {
                // No big sun / moon here: the small time-of-day icons show it, with a ring on this dose.
                HStack(spacing: WidgetLayout.dayLabelSpacing) {
                    DoseTime(dose: state.focus, dayLabel: state.dayLabel, size: WidgetLayout.mediumTimeSize,
                             isStacked: true)
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    DoseDots(doses: state.dayDoses, palette: palette, current: state.focus)
                }
                .padding(.horizontal, WidgetLayout.mediumRowInset)
                .frame(maxHeight: .infinity)
                MealStepsCapsule(dose: state.focus, pillWidth: WidgetLayout.mediumPillWidth, height: 0,
                                 fillsHeight: true)
                if state.canTick(state.focus) {
                    // Its alarm time has come: blue ✓ to tap; turns green the moment it's tapped.
                    // Tap the green ✓ again to undo.
                    TickToggle(dose: state.focus) { isOn in
                        Image(systemName: "checkmark")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(isOn ? Color.green : Color(.brandPrimary), in: .capsule)
                    }
                    .frame(maxHeight: .infinity)
                    .accessibilityLabel(Text("Mark as taken", comment: "Widget: button that marks the next dose taken"))
                } else {
                    // Not time yet: a faint ✓ that can't be tapped; it turns blue when the alarm rings.
                    Image(systemName: "checkmark")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(palette.text.opacity(0.35))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(palette.text.opacity(0.1), in: .capsule)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

/// A ✓ on the widget, built as a Toggle: widgets show a toggle's new state the instant it's tapped
/// (a Button waits for its intent to finish and the widget to reload, which felt slow).
/// The intent runs inside the widget: the dose is saved as taken, its alarms are cancelled,
/// and the app logs it when it next opens. Tapping a green ✓ again undoes it.
private struct TickToggle<Label: View>: View {
    let dose: WidgetSnapshot.Dose
    @ViewBuilder let label: (_ isOn: Bool) -> Label

    var body: some View {
        Toggle(isOn: dose.isTaken,
               intent: WidgetTickIntent(medicationID: dose.medicationID.uuidString, day: dose.day,
                                        slotIndex: dose.slotIndex)) {
            EmptyView()
        }
        .toggleStyle(TickToggleStyle(label: label))
    }
}

/// Draws the toggle with the widget's own ✓ look, on or off.
private struct TickToggleStyle<Label: View>: ToggleStyle {
    let label: (_ isOn: Bool) -> Label

    func makeBody(configuration: Configuration) -> some View {
        // In a widget the system handles the tap (and runs the intent); the style only draws it.
        label(configuration.isOn)
    }
}

/// The widget's ✓. A plain App Intent, so it runs in the widget's own process and the widget
/// redraws straight away (the app's "Taken" intent first has to start the app, which is slow).
/// The toggle sets `value`: on = ticked, off = undone (tapping a green ✓ again).
struct WidgetTickIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Tick dose"
    static let isDiscoverable = false

    @Parameter(title: "Medicine") var medicationID: String
    @Parameter(title: "Day") var day: Date
    @Parameter(title: "Dose") var slotIndex: Int
    @Parameter(title: "Taken") var value: Bool

    init() {}
    init(medicationID: String, day: Date, slotIndex: Int) {
        self.medicationID = medicationID
        self.day = day
        self.slotIndex = slotIndex
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: medicationID) else { return .result() }
        guard value else {
            // Undo. The dose's alarm comes back when the app next opens (it re-books every alarm).
            WidgetStore.untick(medicationID: id, day: day, slotIndex: slotIndex)
            return .result()
        }
        WidgetStore.tick(medicationID: id, day: day, slotIndex: slotIndex)
        // Turn off the dose's alarm and its "ring again" reminders, so it never rings once taken.
        // (The app also re-syncs every alarm when it next opens.)
        for reminder in 0...DoseAlarmID.maxReminders {
            try? AlarmManager.shared.cancel(id: DoseAlarmID.make(medicationID: id, day: day,
                                                                 slotIndex: slotIndex, reminder: reminder))
        }
        return .result()
    }
}

private struct LargeDoseView: View {
    let state: NextDoseState
    let palette: WidgetPalette

    var body: some View {
        VStack(alignment: .leading, spacing: WidgetLayout.largeSpacing) {
            // No big time or name here: each dose's time is on its tile, and the photo shows the medicine.
            // Only the day, when it isn't today.
            if state.dayLabel != nil {
                DayLabelText(dayLabel: state.dayLabel, time: state.focus.time)
                    .frame(maxWidth: .infinity)
            }
            HStack(spacing: WidgetLayout.largeSpacing) {
                BoxPhoto(medicationID: state.focus.medicationID)
                MealSteps(dose: state.focus, pillWidth: WidgetLayout.largePillWidth, iconSize: WidgetLayout.largeIconSize,
                          axis: .vertical)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white, in: .rect(cornerRadius: WidgetLayout.tileCornerRadius))
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: WidgetLayout.largeSpacing) {
                ForEach(state.dayDoses.prefix(WidgetLayout.maxTiles), id: \.self) { dose in
                    // Every dose is a tick to tap (and tap again to undo), whatever its time or day.
                    DoseTile(dose: dose, canTake: state.canTick(dose))
                }
            }
            .frame(height: WidgetLayout.tileHeight)
        }
    }
}

// MARK: - Pieces

/// Sun / moon in a circle.
private struct PeriodBadge: View {
    let period: DayPeriod
    let palette: WidgetPalette
    let size: CGFloat

    var body: some View {
        Image(systemName: period.symbolName)
            .font(.system(size: size * 0.45, weight: .medium))
            .foregroundStyle(palette.badgeSymbol)
            .frame(width: size, height: size)
            .background(palette.badge, in: .circle)
            .accessibilityHidden(true)
    }
}

/// The dose time, e.g. "4:00 PM"; with "Tomorrow" (or the weekday) when it isn't today —
/// above the time in the small widget, beside it in the others.
private struct DoseTime: View {
    let dose: WidgetSnapshot.Dose
    let dayLabel: NextDoseState.DayLabel?
    let size: CGFloat
    var isStacked = false

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: WidgetLayout.dayLabelSpacing))
        layout {
            if isStacked { day }
            Text(dose.time, format: .dateTime.hour().minute())
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if !isStacked { day }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Next dose: \(dose.name), \(Text(dose.time, format: .dateTime.weekday(.wide).hour().minute()))",
                                 comment: "Widget: VoiceOver for the next dose, e.g. Next dose: Panadol, Monday 4:00 PM"))
    }

    private var day: some View {
        DayLabelText(dayLabel: dayLabel, time: dose.time)
    }
}

/// "Tomorrow", or the weekday, for a dose that isn't today (nothing when it is).
private struct DayLabelText: View {
    let dayLabel: NextDoseState.DayLabel?
    let time: Date

    var body: some View {
        if let dayLabel {
            Group {
                switch dayLabel {
                case .tomorrow: Text("Tomorrow", comment: "Widget: the next dose is tomorrow")
                case .weekday: Text(time, format: .dateTime.weekday(.wide))
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .opacity(0.75)
        }
    }
}

/// One small sun / moon per dose of the day (the same time-of-day icons as the profile),
/// white on green once that dose is taken. The dose the widget shows (if not taken) has a ring.
private struct DoseDots: View {
    let doses: [WidgetSnapshot.Dose]
    let palette: WidgetPalette
    var current: WidgetSnapshot.Dose? = nil

    var body: some View {
        HStack(spacing: WidgetLayout.dotSpacing) {
            ForEach(doses.prefix(WidgetLayout.maxDots), id: \.self) { dose in
                Image(systemName: DayPeriod(dose: dose).symbolName)
                    .font(.system(size: WidgetLayout.dotSize * 0.55, weight: .semibold))
                    .foregroundStyle(dose.isTaken ? Color.white : palette.pending)
                    .frame(width: WidgetLayout.dotSize, height: WidgetLayout.dotSize)
                    .background(dose.isTaken ? Color.green : palette.pending.opacity(0.18), in: .circle)
                    .overlay {
                        if dose == current && !dose.isTaken {
                            Circle().strokeBorder(palette.text, lineWidth: 2)
                        }
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(doses.filter(\.isTaken).count) of \(doses.count) doses taken today",
                                 comment: "Accessibility label for a medicine's progress today"))
    }
}

/// White capsule: the meal (or bed / empty stomach) and the pills, in the order to follow.
private struct MealStepsCapsule: View {
    let dose: WidgetSnapshot.Dose
    let pillWidth: CGFloat
    var height = WidgetLayout.capsuleHeight
    /// Stretch to the height it's given (medium), instead of a fixed height.
    var fillsHeight = false

    var body: some View {
        MealSteps(dose: dose, pillWidth: pillWidth, iconSize: pillWidth * 0.62, axis: .horizontal)
            .padding(.horizontal, WidgetLayout.capsulePadding)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: fillsHeight ? .infinity : nil)
            .background(.white, in: .capsule)
    }
}

private struct MealSteps: View {
    let dose: WidgetSnapshot.Dose
    let pillWidth: CGFloat
    let iconSize: CGFloat
    let axis: Axis

    private enum Step { case pills, meal, sleep, emptyStomach }

    private var steps: (Step, Step) {
        switch dose.mealTiming {
        case "beforeMeal": (.pills, .meal)
        case "emptyStomach": (.emptyStomach, .pills)
        case "beforeSleep": (.pills, .sleep)
        default: (.meal, .pills)
        }
    }

    var body: some View {
        HStack(spacing: WidgetLayout.stepSpacing) {
            view(for: steps.0)
            // "forward" mirrors in Arabic, so it always points from the first step to the second.
            Image(systemName: "arrow.forward")
                .font(.system(size: iconSize * 0.55, weight: .semibold))
                .foregroundStyle(.black)
            view(for: steps.1)
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func view(for step: Step) -> some View {
        switch step {
        case .pills:
            PillIcons(halves: dose.pillHalves, width: pillWidth, axis: axis)
        case .meal:
            Image(systemName: "fork.knife")
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(Color(.whenIcon))
        case .sleep:
            Image(systemName: "bed.double.fill")
                .font(.system(size: iconSize))
                .foregroundStyle(Color(.whenIcon))
        case .emptyStomach:
            Image(.emptyStomach)
                .resizable()
                .scaledToFit()
                .frame(width: iconSize * 1.2, height: iconSize * 1.2)
                .foregroundStyle(Color(.whenIcon))
        }
    }
}

/// The app's pill, repeated for the dose: up to 3, "×5" above that, "½" for a half.
private struct PillIcons: View {
    let halves: Int
    let width: CGFloat
    let axis: Axis

    var body: some View {
        let layout = axis == .horizontal
            ? AnyLayout(HStackLayout(spacing: WidgetLayout.pillSpacing))
            : AnyLayout(VStackLayout(spacing: WidgetLayout.pillSpacing))
        layout {
            if halves == 1 {
                Text(verbatim: "½").font(.headline).foregroundStyle(.black)
                pill
            } else if halves / 2 <= WidgetLayout.maxPills {
                ForEach(0..<max(halves / 2, 1), id: \.self) { _ in pill }
            } else {
                pill
                Text(verbatim: "×\(halves / 2)")
                    .font(.headline)
                    .foregroundStyle(Color(.brandPrimary))
            }
        }
    }

    private var pill: some View {
        Image(.pillCapsule).resizable().scaledToFit().frame(width: width)
    }
}

/// ✓ in a green circle when taken; an empty ring when not.
private struct StatusNode: View {
    let isTaken: Bool
    let palette: WidgetPalette

    var body: some View {
        ZStack {
            if isTaken {
                Circle().fill(Color.green)
                Image(systemName: "checkmark")
                    .font(.system(size: WidgetLayout.nodeSize * 0.45, weight: .bold))
                    .foregroundStyle(.white)
            } else {
                Circle().strokeBorder(palette.pending, lineWidth: 2)
            }
        }
        .frame(width: WidgetLayout.nodeSize, height: WidgetLayout.nodeSize)
        .accessibilityHidden(true)
    }
}

/// Large: one of the medicine's doses — time of day, taken or not, and the time.
/// When `canTake`, the whole tile is a tick: tapping it logs the dose (like ✓ on Home).
private struct DoseTile: View {
    let dose: WidgetSnapshot.Dose
    let canTake: Bool

    var body: some View {
        if canTake {
            TickToggle(dose: dose) { isOn in
                content(isTaken: isOn)
            }
            .accessibilityLabel(Text("Mark \(Text(dose.time, format: .dateTime.hour().minute())) as taken",
                                     comment: "Widget: VoiceOver for a dose tile that marks it taken, e.g. Mark 8:00 AM as taken"))
        } else {
            content(isTaken: dose.isTaken)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(dose.isTaken
                    ? Text("\(Text(dose.time, format: .dateTime.hour().minute())), taken",
                           comment: "Widget: VoiceOver for a dose that's taken, e.g. 8:00 AM, taken")
                    : Text(dose.time, format: .dateTime.hour().minute()))
        }
    }

    /// - Parameter isTaken: the toggle's state, so the tick turns green the moment it's tapped.
    private func content(isTaken: Bool) -> some View {
        VStack(spacing: WidgetLayout.tileInnerSpacing) {
            HStack(spacing: WidgetLayout.tileInnerSpacing) {
                Image(systemName: DayPeriod(dose: dose).symbolName)
                    .font(.title3)
                ZStack {
                    StatusNode(isTaken: isTaken,
                               palette: WidgetPalette(background: .clear, text: .clear, badge: .clear, badgeSymbol: .clear,
                                                      pending: canTake ? Color(.brandPrimary) : Color(.systemGray4)))
                    if canTake && !isTaken {
                        // A faint tick in the ring shows it can be tapped.
                        Image(systemName: "checkmark")
                            .font(.system(size: WidgetLayout.nodeSize * 0.45, weight: .bold))
                            .foregroundStyle(Color(.brandPrimary).opacity(0.35))
                    }
                }
            }
            Text(dose.time, format: .dateTime.hour().minute())
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white, in: .rect(cornerRadius: WidgetLayout.tileCornerRadius))
        .contentShape(.rect(cornerRadius: WidgetLayout.tileCornerRadius))
    }
}

/// The medicine box photo the app saved for the widget (a pill if there's none).
private struct BoxPhoto: View {
    let medicationID: UUID
    var cornerRadius = WidgetLayout.tileCornerRadius
    var background = Color.white

    var body: some View {
        // The space decides the size; the photo fills it from an overlay, so a tall or wide photo
        // can't make the layout bigger than the widget (it's cropped to the frame instead).
        background
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if let url = WidgetStore.photoURL(for: medicationID),
                   let image = UIImage(contentsOfFile: url.path()) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(.pillCapsule)
                        .resizable()
                        .scaledToFit()
                        .padding(WidgetLayout.largeSpacing * 2)
                }
            }
        .clipShape(.rect(cornerRadius: cornerRadius))
        .accessibilityHidden(true)
    }
}

/// Medium: the box photo in a white frame (إطار), like a printed photo, with a thin line around the picture.
private struct FramedBoxPhoto: View {
    let medicationID: UUID

    var body: some View {
        let outer = WidgetLayout.tileCornerRadius
        let inner = outer - WidgetLayout.photoFrameWidth
        BoxPhoto(medicationID: medicationID, cornerRadius: inner,
                 background: Color(.brandPrimary).opacity(0.08))
            .overlay {
                RoundedRectangle(cornerRadius: inner)
                    .strokeBorder(.black.opacity(0.1), lineWidth: 1)
            }
            .padding(WidgetLayout.photoFrameWidth)
            .background {
                // Shadow on the frame only, not on the picture inside it.
                RoundedRectangle(cornerRadius: outer)
                    .fill(.white)
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
            }
    }
}

/// No medicine with a time yet.
private struct NoDosesView: View {
    var body: some View {
        VStack(spacing: WidgetLayout.mediumSpacing) {
            Image(.pillCapsule)
                .resizable()
                .scaledToFit()
                .frame(width: WidgetLayout.mediumPillWidth * 1.6)
            Text("No doses", comment: "Widget: shown when no medicine has a dose time")
                .font(.headline)
                .foregroundStyle(WidgetPalette.morning.text)
        }
    }
}

// MARK: - Layout

private enum WidgetLayout {
    static let mediumBadge: CGFloat = 32
    /// Medium: height of the meal → pills capsule and of the ✓.
    static let mediumRowHeight: CGFloat = 38
    static let mediumRowSpacing: CGFloat = 8
    /// Small: the "When" steps (meal / bed / empty stomach → pills) in the white card.
    static let whenIconSize: CGFloat = 26
    static let whenPillWidth: CGFloat = 24
    /// Medium: the top row sits a little in, to line up with the rounded rows under it.
    static let mediumRowInset: CGFloat = 4
    /// White border around the medium widget's photo.
    static let photoFrameWidth: CGFloat = 6
    static let largeBadge: CGFloat = 46
    static let smallTimeSize: CGFloat = 30
    static let mediumTimeSize: CGFloat = 22
    static let largeTimeSize: CGFloat = 34
    static let dayLabelSpacing: CGFloat = 6
    static let mediumPillWidth: CGFloat = 30
    static let largePillWidth: CGFloat = 54
    static let largeIconSize: CGFloat = 44
    static let capsuleHeight: CGFloat = 48
    static let capsulePadding: CGFloat = 10
    static let mediumSpacing: CGFloat = 10
    static let mediumBottomHeight: CGFloat = 46
    static let largeSpacing: CGFloat = 12
    static let stepSpacing: CGFloat = 8
    static let pillSpacing: CGFloat = 4
    static let maxPills = 3
    /// The small time-of-day circles for today's doses.
    static let dotSize: CGFloat = 22
    static let dotSpacing: CGFloat = 4
    static let maxDots = 4
    static let nodeSize: CGFloat = 28
    static let tileHeight: CGFloat = 76
    static let tileCornerRadius: CGFloat = 18
    static let tileInnerSpacing: CGFloat = 6
    static let maxTiles = 4
}

// MARK: - Samples (widget gallery and previews)

enum WidgetSample {
    /// Midnights ahead in the timeline, so the day changes over even if the app isn't opened.
    static let daysOfMidnights = 3

    /// A twice-daily medicine (2 pills after meal): 8 AM taken, 4 PM next, 11 PM later.
    static func doses(firstHour: Int = 8, takenCount: Int = 1, now: Date = .now) -> [WidgetSnapshot.Dose] {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: now)
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()
        return [firstHour, 16, 23].enumerated().compactMap { index, hour in
            guard let time = calendar.date(byAdding: .hour, value: hour, to: day) else { return nil }
            return WidgetSnapshot.Dose(medicationID: id, day: day, slotIndex: index, time: time,
                                       isTaken: index < takenCount, name: "Amoxicillin",
                                       mealTiming: "afterMeal", pillHalves: 4,
                                       timeOfDay: ["morning", "noon", "night"][index])
        }
    }

    /// The sample above plus a once-daily medicine (1 pill on an empty stomach at 9 PM), for ‹ ›.
    static func twoMedicines(takenCount: Int = 1) -> [WidgetSnapshot.Dose] {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: .now)
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000002") ?? UUID()
        let second = calendar.date(byAdding: .hour, value: 21, to: day).map {
            WidgetSnapshot.Dose(medicationID: id, day: day, slotIndex: 0, time: $0, isTaken: false,
                                name: "Omeprazole", mealTiming: "emptyStomach", pillHalves: 2)
        }
        return (doses(takenCount: takenCount) + [second].compactMap { $0 }).sorted { $0.time < $1.time }
    }
}

#Preview("Large · 2 medicines", as: .systemLarge) {
    MedicineWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.twoMedicines())
}

#Preview("Medium · 2 medicines", as: .systemMedium) {
    MedicineWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.twoMedicines())
}

#Preview("Small · 2 medicines", as: .systemSmall) {
    NextDoseWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.twoMedicines())
}

#Preview("Small · night", as: .systemSmall) {
    NextDoseWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.doses(takenCount: 2))
}

#Preview("Medium · evening", as: .systemMedium) {
    MedicineWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.doses(takenCount: 1))
}

#Preview("Large · morning", as: .systemLarge) {
    MedicineWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.doses(takenCount: 0))
}

#Preview("Small · midday", as: .systemSmall) {
    NextDoseWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.doses(firstHour: 12, takenCount: 0))
}

#Preview("Medium · tomorrow", as: .systemMedium) {
    MedicineWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.doses(firstHour: 3, takenCount: 0,
                                                        now: .now.addingTimeInterval(24 * 60 * 60)))
}

#Preview("Large · tomorrow", as: .systemLarge) {
    MedicineWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.doses(firstHour: 3, takenCount: 0,
                                                        now: .now.addingTimeInterval(24 * 60 * 60)))
}

#Preview("Medium · all taken", as: .systemMedium) {
    MedicineWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.doses(takenCount: 3))
}

#Preview("Small · all taken", as: .systemSmall) {
    NextDoseWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.doses(takenCount: 3))
}

#Preview("Large · all taken", as: .systemLarge) {
    MedicineWidget()
} timeline: {
    NextDoseEntry(date: .now, doses: WidgetSample.doses(takenCount: 3))
}
