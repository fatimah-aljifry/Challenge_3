//
//  HistoryView.swift
//  MedSign
//
//  View: History (opened from the clock in Home's header). Past days, newest first:
//  each medicine's photo, when it was due, and whether it was taken (✓ + time) or missed (✕).
//

import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Medication.startDate) private var medications: [Medication]
    @State private var viewModel: HistoryViewModel

    init(viewModel: HistoryViewModel = HistoryViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        let days = viewModel.days(for: medications)
        Group {
            if days.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("No history yet", comment: "History screen when nothing was taken or missed yet")
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                } description: {
                    Text("Doses you take will show here.", comment: "History screen empty message")
                }
            } else {
                List {
                    ForEach(days) { day in
                        Section {
                            ForEach(day.entries) { entry in
                                HistoryRow(entry: entry)
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        if viewModel.canMarkNotTaken(entry) {
                                            Button {
                                                viewModel.markNotTaken(entry, in: modelContext)
                                            } label: {
                                                Label {
                                                    Text("Not taken", comment: "Button that marks the last dose as not taken")
                                                } icon: {
                                                    Image(systemName: "arrow.uturn.backward")
                                                }
                                            }
                                            // The app's yellow (the old sign-language icon's colour).
                                            .tint(Color(.signAccent))
                                        }
                                    }
                            }
                        } header: {
                            sectionHeader(day)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(Text("History", comment: "History screen title, and the label of the button that opens it"))
        .navigationBarTitleDisplayMode(.large)
        // Back button shows only the arrow: iOS would write "Back" in the launch language, not the chosen one.
        .toolbarRole(.editor)
        .toolbarVisibility(.visible, for: .navigationBar)
        .onAppear { viewModel.refreshDate() }
        .alert(
            Text("Something went wrong", comment: "Error alert title"),
            isPresented: isShowingError,
            presenting: viewModel.errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    /// "Today", "Yesterday" or the date, with "taken / total" on the other side.
    private func sectionHeader(_ day: HistoryViewModel.Day) -> some View {
        HStack {
            Group {
                if viewModel.isToday(day) {
                    Text("Today", comment: "Home progress card title")
                } else if viewModel.isYesterday(day) {
                    Text("Yesterday", comment: "History section title for the day before today")
                } else {
                    Text(day.date, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                }
            }
            .accessibilityAddTraits(.isHeader)
            Spacer()
            if day.totalCount > 0 {
                Text("\(day.takenCount) / \(day.totalCount)",
                     comment: "Home progress: doses taken / doses scheduled today")
                    .monospacedDigit()
                    .accessibilityLabel(Text("\(day.takenCount) of \(day.totalCount) doses taken",
                                             comment: "Accessibility label for a History day's count"))
            }
        }
        .font(.headline)
        .foregroundStyle(.primary)
        .textCase(nil)
    }

    private var isShowingError: Binding<Bool> {
        Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )
    }
}

// MARK: - Layout

private enum Layout {
    static let rowSpacing: CGFloat = 12
    static let textSpacing: CGFloat = 2
    static let photoSize: CGFloat = 48
    static let photoCornerRadius: CGFloat = 12
    static let statusIconSize: CGFloat = 24
}

// MARK: - Row

/// Photo, name, due time, and ✓ taken at … / ✕ missed.
private struct HistoryRow: View {
    let entry: HistoryViewModel.Entry

    var body: some View {
        HStack(spacing: Layout.rowSpacing) {
            photo
            VStack(alignment: .leading, spacing: Layout.textSpacing) {
                Text(entry.medication.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                detail
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            statusIcon
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var detail: some View {
        switch entry.kind {
        case .taken(let log, _):
            Text("Taken at \(log.takenAt, format: .dateTime.hour().minute())",
                 comment: "History: when a dose was checked off, e.g. Taken at 8:05 AM")
        case .missed(let scheduledTime):
            Text("Missed · \(scheduledTime, format: .dateTime.hour().minute())",
                 comment: "History: a dose that wasn't taken, with the time it was due, e.g. Missed · 8:00 AM")
        case .asNeeded(let log):
            Text("As needed · \(log.takenAt, format: .dateTime.hour().minute())",
                 comment: "History: an as-needed dose with the time it was taken, e.g. As needed · 3:10 PM")
        }
    }

    @ViewBuilder private var statusIcon: some View {
        switch entry.kind {
        case .taken, .asNeeded:
            Image(systemName: "checkmark.circle.fill")
                .resizable()
                .foregroundStyle(.white, .green)
                .frame(width: Layout.statusIconSize, height: Layout.statusIconSize)
        case .missed:
            Image(systemName: "xmark.circle.fill")
                .resizable()
                .foregroundStyle(.white, .red)
                .frame(width: Layout.statusIconSize, height: Layout.statusIconSize)
        }
    }

    private var photo: some View {
        Group {
            if let image = UIImage(data: entry.medication.thumbnailData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "pills")
                    .font(.title3)
                    .foregroundStyle(Color(.brandPrimary))
            }
        }
        .frame(width: Layout.photoSize, height: Layout.photoSize)
        .background(Color(.surface))
        .clipShape(.rect(cornerRadius: Layout.photoCornerRadius))
        .accessibilityHidden(true)
    }
}

// MARK: - Previews

#Preview("History") {
    NavigationStack {
        HistoryView()
    }
    .modelContainer(HistoryPreviewData.container())
}

#Preview("Empty") {
    NavigationStack {
        HistoryView()
    }
    .modelContainer(for: [Medication.self, DoseLog.self], inMemory: true)
}

#Preview("Arabic (RTL)") {
    NavigationStack {
        HistoryView()
    }
    .modelContainer(HistoryPreviewData.container())
    .environment(\.locale, Locale(identifier: "ar"))
    .environment(\.layoutDirection, .rightToLeft)
}

/// Three days of doses: some taken, some missed.
private enum HistoryPreviewData {
    static func container() -> ModelContainer {
        let container = try! ModelContainer(
            for: Medication.self, DoseLog.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let calendar = Calendar.current
        let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: calendar.startOfDay(for: .now))!
        func add(_ name: String, _ frequency: Frequency, hour: Int, color: UIColor?) -> Medication {
            let photo = color.map { color in
                UIGraphicsImageRenderer(size: CGSize(width: 96, height: 96)).jpegData(withCompressionQuality: 0.8) {
                    color.setFill()
                    $0.fill(CGRect(x: 0, y: 0, width: 96, height: 96))
                }
            } ?? Data()
            let medication = Medication(
                name: name, strength: "", mealTiming: .afterMeal, pillCount: .one,
                frequency: frequency, firstDoseMinute: hour * 60, courseDuration: .standard,
                startDate: threeDaysAgo, photoData: photo, thumbnailData: photo
            )
            context.insert(medication)
            return medication
        }
        let omeprazole = add("Omeprazole", .twiceDaily, hour: 8, color: .systemTeal)
        let paracetamol = add("Paracetamol", .onceDaily, hour: 9, color: nil)
        let ibuprofen = add("Ibuprofen", .asNeeded, hour: 8, color: .systemOrange)
        for dayOffset in 0...3 {
            let day = calendar.date(byAdding: .day, value: -dayOffset, to: calendar.startOfDay(for: .now))!
            let at = { (hour: Int) in calendar.date(byAdding: .minute, value: hour * 60 + 5, to: day)! }
            omeprazole.logDose(slotIndex: 0, on: day, takenAt: at(8))
            if dayOffset != 2 { omeprazole.logDose(slotIndex: 1, on: day, takenAt: at(20)) }
            if dayOffset != 1 { paracetamol.logDose(slotIndex: 0, on: day, takenAt: at(9)) }
            if dayOffset == 1 { ibuprofen.logDose(slotIndex: nil, on: day, takenAt: at(15)) }
        }
        return container
    }
}
