import SwiftUI

struct MonthView: View {
    @State private var month = Calendar.current.dateInterval(of: .month, for: Date())!.start

    var body: some View {
        let cal = Calendar.current
        let days = cal.range(of: .day, in: .month, for: month)!.count
        let leading = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let symbols = Array(cal.veryShortWeekdaySymbols[(cal.firstWeekday - 1)...] + cal.veryShortWeekdaySymbols[..<(cal.firstWeekday - 1)])
        let cells: [Int?] = Array(repeating: nil, count: leading) + (1...days).map { Optional($0) }

        VStack(spacing: 8) {
            HStack {
                Text(month, format: .dateTime.month(.wide).year()).font(.headline)
                Spacer()
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                Button { month = cal.dateInterval(of: .month, for: Date())!.start } label: { Image(systemName: "circle.fill").font(.system(size: 6)) }
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
            }
            .buttonStyle(.borderless)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(symbols.indices, id: \.self) { Text(symbols[$0]).font(.caption2).foregroundStyle(.secondary) }
                ForEach(cells.indices, id: \.self) { i in
                    if let d = cells[i] {
                        let date = cal.date(byAdding: .day, value: d - 1, to: month)!
                        let today = cal.isDateInToday(date)
                        Text("\(d)")
                            .font(.callout).monospacedDigit()
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(today ? Color.red : .clear))
                            .foregroundStyle(today ? .white : .primary)
                    } else {
                        Color.clear.frame(width: 26, height: 26)
                    }
                }
            }
        }
    }

    private func shift(_ n: Int) {
        month = Calendar.current.date(byAdding: .month, value: n, to: month)!
    }
}
