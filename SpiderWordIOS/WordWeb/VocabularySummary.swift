import Charts
import SwiftUI

struct VocabularySummary: View {
    let record: VocabularyRecord
    let history: [VocabularyRecord]
    let theme: WordTheme

    var body: some View {
        let trend = VocabularyTrend(history: history, theme: theme)
        ViewThatFits(in: .horizontal) {
            Grid(horizontalSpacing: 22) {
                GridRow {
                    scores.frame(minWidth: 280)
                    trend.frame(minWidth: 320).gridCellUnsizedAxes(.vertical)
                }
            }
            VStack(spacing: 16) {
                scores
                trend
            }
        }
    }

    private var scores: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                Text("约 \(record.known.formatted()) 词")
                    .font(WordTheme.chinese(size: 34, relativeTo: .largeTitle))
                    .foregroundStyle(theme.jade)
                    .accessibilityIdentifier("wordnet.vocabulary.estimate")
                Text("在词表的 \(record.total.formatted()) 个代表词中估算")
                    .font(.subheadline)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(12)
            .background(theme.well, in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(theme.rule) }

            Grid(horizontalSpacing: 9, verticalSpacing: 6) {
                ForEach(record.bands, id: \.band) { band in
                    GridRow {
                        Text("第 \(band.band) 档")
                        GeometryReader { bar in
                            let share = CGFloat(band.known) / CGFloat(max(1, band.total))
                            Capsule().fill(theme.rule.opacity(0.3))
                                .overlay(alignment: .leading) {
                                    Capsule().fill(theme.jade).frame(width: bar.size.width * share)
                                }
                        }
                        .frame(height: 6)
                        Text("\(band.known.formatted()) / \(band.total.formatted())")
                            .gridColumnAlignment(.trailing)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("第 \(band.band) 档，共 \(band.total) 词，预计认识 \(band.known) 词")
                }
            }
            .font(.system(size: 13).monospacedDigit())
        }
        .foregroundStyle(theme.muted)
    }
}

struct VocabularyTrend: View {
    let history: [VocabularyRecord]
    let theme: WordTheme

    var body: some View {
        let peak = history.lazy.map(\.known).max() ?? 0
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("词汇量趋势")
                    .font(WordTheme.chinese(size: 18, relativeTo: .headline))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text("共 \(history.count) 次")
            }
            if let first = history.first, let last = history.last {
                plot(first: first.date, last: last.date, peak: peak)
                    .frame(minHeight: 145, maxHeight: .infinity)
            } else {
                Text("完成词汇量测试后可查看趋势")
            }
        }
        .font(.system(size: 13).monospacedDigit())
        .foregroundStyle(theme.muted)
        .padding(14)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(theme.rule) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("词汇量趋势")
        .accessibilityValue("共 \(history.count) 次测试，最高 \(peak) 词，最近 \(history.last?.known ?? 0) 词")
        .accessibilityIdentifier("wordnet.vocabulary.trend")
    }

    private func plot(first: Date, last: Date, peak: Int) -> some View {
        // Match the web scale, including a nonzero range for an all-zero history.
        let step = max(2, pow(10, floor(log10(Double(max(1, peak)))) - 1))
        let ceiling = Int(step * max(1, ceil(Double(peak) * 1.08 / step)))
        let single = first == last
        let domain = single ? first.addingTimeInterval(-1)...last.addingTimeInterval(1) : first...last
        let format = dateFormat(first: first, last: last)
        return Chart(history) { record in
            LineMark(x: .value("时间", record.date), y: .value("词汇量", record.known))
                .foregroundStyle(theme.jade)
                .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                .symbol(.circle)
                .symbolSize(24)
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: 0...ceiling)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, ceiling / 2, ceiling]) {
                AxisGridLine().foregroundStyle(theme.rule.opacity(0.55))
                AxisValueLabel().foregroundStyle(theme.muted)
            }
        }
        .chartXAxis {
            AxisMarks(preset: single ? .aligned : .automatic, values: single ? [first] : [first, last]) { tick in
                if let date = tick.as(Date.self) {
                    AxisValueLabel(centered: false, anchor: single ? .top : tick.index == 0 ? .topLeading : .topTrailing) {
                        Text(date, format: format).foregroundStyle(theme.muted)
                    }
                }
            }
        }
    }

    private func dateFormat(first: Date, last: Date) -> Date.FormatStyle {
        let style = Date.FormatStyle.dateTime.locale(Locale(identifier: "zh_CN"))
        let date = style.year().month(.twoDigits).day(.twoDigits)
        let time = style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        if first == last { return date.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits) }
        guard Calendar.current.isDate(first, inSameDayAs: last) else { return date }
        return last.timeIntervalSince(first) < 60 ? time.second(.twoDigits) : time
    }
}
