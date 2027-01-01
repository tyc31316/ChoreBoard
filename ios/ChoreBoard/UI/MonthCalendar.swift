import SwiftUI
import UIKit

/// 系統的月曆元件（UICalendarView）。每一天下方可以畫幾個圓點；
/// 一個圓點有好幾種顏色代表一起做，沒有顏色的空心圓點代表還沒人認領。
struct MonthCalendar: UIViewRepresentable {
    typealias Dot = [UIColor]

    var range: ClosedRange<Day>
    var dots: [Day: [Dot]]
    /// 沒有給就只能看，不能選
    var selection: Binding<Day>?
    var onMonthChange: (Day) -> Void = { _ in }

    private static let gregorian: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "zh_Hant_TW")
        c.firstWeekday = 2
        return c
    }()

    private static func components(_ d: Day) -> DateComponents {
        let v = d.ymd
        return DateComponents(calendar: gregorian, year: v.year, month: v.month, day: v.day)
    }

    private static func day(_ c: DateComponents) -> Day? {
        guard let y = c.year, let m = c.month else { return nil }
        return Day(year: y, month: m, day: c.day ?? 1)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        view.calendar = Self.gregorian
        view.locale = Self.gregorian.locale!
        view.fontDesign = .default
        view.delegate = context.coordinator
        view.availableDateRange = interval
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let selection {
            let single = UICalendarSelectionSingleDate(delegate: context.coordinator)
            view.selectionBehavior = single
            single.selectedDate = Self.components(selection.wrappedValue)
        } else {
            view.visibleDateComponents = Self.components(range.upperBound)
        }
        return view
    }

    private var interval: DateInterval { DateInterval(start: range.lowerBound.date, end: range.upperBound.date) }

    func updateUIView(_ view: UICalendarView, context: Context) {
        let old = context.coordinator.parent
        context.coordinator.parent = self
        if old.range != range { view.availableDateRange = interval }
        if let selection, let single = view.selectionBehavior as? UICalendarSelectionSingleDate {
            let now = single.selectedDate.flatMap(Self.day)
            if now != selection.wrappedValue { single.setSelected(Self.components(selection.wrappedValue), animated: true) }
        }
        let changed = Set(old.dots.keys).union(dots.keys).filter { old.dots[$0] != dots[$0] }
        if !changed.isEmpty { view.reloadDecorations(forDateComponents: changed.map(Self.components), animated: false) }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        let fitted = uiView.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                    withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: fitted.height)
    }

    final class Coordinator: NSObject, UICalendarViewDelegate, UICalendarSelectionSingleDateDelegate {
        var parent: MonthCalendar
        init(_ parent: MonthCalendar) { self.parent = parent }

        func calendarView(_ view: UICalendarView, decorationFor components: DateComponents) -> UICalendarView.Decoration? {
            guard let day = MonthCalendar.day(components), let dots = parent.dots[day], !dots.isEmpty else { return nil }
            return .customView { UIImageView(image: Self.draw(Array(dots.prefix(4)))) }
        }

        func calendarView(_ view: UICalendarView, didChangeVisibleDateComponentsFrom previous: DateComponents) {
            let c = view.visibleDateComponents
            if let y = c.year, let m = c.month { parent.onMonthChange(Day(year: y, month: m, day: 1)) }
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate components: DateComponents?) {
            if let day = components.flatMap(MonthCalendar.day) { parent.selection?.wrappedValue = day }
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, canSelectDate components: DateComponents?) -> Bool { components != nil }

        private static func draw(_ dots: [Dot]) -> UIImage {
            let d: CGFloat = 7, gap: CGFloat = 3
            return UIGraphicsImageRenderer(size: CGSize(width: CGFloat(dots.count) * (d + gap) - gap, height: d)).image { ctx in
                for (i, colors) in dots.enumerated() {
                    let rect = CGRect(x: CGFloat(i) * (d + gap), y: 0, width: d, height: d)
                    if colors.isEmpty {
                        UIColor.systemGray.setStroke()
                        let ring = UIBezierPath(ovalIn: rect.insetBy(dx: 0.75, dy: 0.75))
                        ring.lineWidth = 1.5
                        ring.stroke()
                        continue
                    }
                    ctx.cgContext.saveGState()
                    UIBezierPath(ovalIn: rect).addClip()
                    let w = d / CGFloat(colors.count)
                    for (k, color) in colors.enumerated() {
                        color.setFill()
                        ctx.fill(CGRect(x: rect.minX + CGFloat(k) * w, y: 0, width: w + 0.5, height: d))
                    }
                    ctx.cgContext.restoreGState()
                }
            }
        }
    }
}
