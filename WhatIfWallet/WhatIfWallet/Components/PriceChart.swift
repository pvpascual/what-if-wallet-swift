import Charts
import SwiftUI

/// Historical price line + gradient area with scrubbing (TRD Section 9.2).
struct PriceChart: View {
    var points: [PricePointDTO]
    var currencyCode: String = "USD"
    var showsAxes: Bool = true

    @State private var selectedDate: Date?

    private var isUp: Bool {
        guard let first = points.first, let last = points.last else { return true }
        return last.close >= first.close
    }

    private var lineColor: Color { isUp ? AppColor.brandTeal : AppColor.lossCoral }

    private var selectedPoint: PricePointDTO? {
        guard let selectedDate else { return nil }
        return points.min {
            abs($0.priceDate.timeIntervalSince(selectedDate)) < abs($1.priceDate.timeIntervalSince(selectedDate))
        }
    }

    private var yDomain: ClosedRange<Double> {
        let closes = points.map(\.close)
        guard let low = closes.min(), let high = closes.max() else { return 0...1 }
        let padding = max((high - low) * 0.08, high * 0.001)
        return max(0, low - padding)...(high + padding)
    }

    var body: some View {
        Chart {
            ForEach(points) { point in
                AreaMark(
                    x: .value("Date", point.priceDate),
                    yStart: .value("Base", yDomain.lowerBound),
                    yEnd: .value("Price", point.close)
                )
                .foregroundStyle(
                    LinearGradient(colors: [lineColor.opacity(0.35), lineColor.opacity(0.02)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .interpolationMethod(.monotone)

                LineMark(x: .value("Date", point.priceDate), y: .value("Price", point.close))
                    .foregroundStyle(lineColor)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .interpolationMethod(.monotone)
            }

            if let selectedPoint {
                RuleMark(x: .value("Selected", selectedPoint.priceDate))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                        VStack(spacing: 2) {
                            Text(CurrencyFormat.money(selectedPoint.close, code: currencyCode))
                                .font(.caption.weight(.semibold).monospacedDigit())
                            Text(DateUtils.priceDayLabel(selectedPoint.priceDate))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(6)
                        .background { RoundedRectangle(cornerRadius: 8).fill(.background) }
                    }
            }
        }
        .chartYScale(domain: yDomain)
        .chartXSelection(value: $selectedDate)
        .chartXAxis(showsAxes ? .automatic : .hidden)
        .chartYAxis(showsAxes ? .automatic : .hidden)
        .accessibilityChartDescriptor(PriceChartDescriptor(points: points, currencyCode: currencyCode))
    }
}

/// Audio Graphs support for VoiceOver (TRD Section 9.2).
private struct PriceChartDescriptor: AXChartDescriptorRepresentable {
    let points: [PricePointDTO]
    let currencyCode: String

    func makeChartDescriptor() -> AXChartDescriptor {
        let closes = points.map(\.close)
        let dates = points.map(\.priceDate.timeIntervalSince1970)
        let xAxis = AXNumericDataAxisDescriptor(
            title: "Date",
            range: (dates.min() ?? 0)...(dates.max() ?? 1),
            gridlinePositions: []
        ) { value in
            DateUtils.priceDayLabel(Date(timeIntervalSince1970: value))
        }
        let yAxis = AXNumericDataAxisDescriptor(
            title: "Price",
            range: (closes.min() ?? 0)...(closes.max() ?? 1),
            gridlinePositions: []
        ) { [currencyCode] value in
            CurrencyFormat.money(value, code: currencyCode)
        }
        let series = AXDataSeriesDescriptor(
            name: "Price",
            isContinuous: true,
            dataPoints: points.map { AXDataPoint(x: $0.priceDate.timeIntervalSince1970, y: $0.close) }
        )
        return AXChartDescriptor(title: "Price history", summary: nil, xAxis: xAxis, yAxis: yAxis,
                                 additionalAxes: [], series: [series])
    }
}

/// Placeholder shown while a chart loads.
struct ChartSkeleton: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(.quaternary)
            .overlay {
                AppIcon.chart.image
                    .font(.largeTitle)
                    .foregroundStyle(.tertiary)
            }
            .accessibilityLabel("Loading chart")
    }
}

#Preview {
    let points = (0..<60).map { day in
        PricePointDTO(priceDate: DateUtils.addingDays(-60 + day, to: .now),
                      close: 100 + Double(day) + sin(Double(day) / 4) * 8)
    }
    PriceChart(points: points)
        .frame(height: 220)
        .padding()
}
