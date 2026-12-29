//
//  Calibration.swift
//  BTrank
//
//  锚点校准：每个评分人、每一天，用"给锚点打的分 vs 平时给锚点打的平均分"的差，
//  修正当天所有评分的整体偏移（只平移，不拉伸尺度）。
//

import Foundation

/// 某个评分人在某一天的校准量
struct CalibrationOffset: Identifiable {
    /// 空字符串 = 没填评分人
    let rater: String
    let day: Date
    /// 当天所有评分要加上的分数（正 = 那天给锚点打得偏低）
    let offset: Double
    /// 用了几个锚点算出来的
    let anchorCount: Int
    /// 当天各锚点偏差的最大值 − 最小值；越大说明锚点之间越不一致
    let spread: Double

    /// 锚点之间差得太多（≥ 2 个锚点且分歧超过 inconsistentSpread），这天的校准不太可靠
    var isInconsistent: Bool {
        anchorCount >= 2 && spread > Calibration.inconsistentSpread
    }

    var id: String { rater + "|" + String(day.timeIntervalSince1970) }
}

enum Calibration {
    /// 校准量上限，避免某一天的异常把整批评分拉得太远
    static let maxOffset = 1.5
    /// 同一天各锚点偏差的分歧超过它，就提示"锚点不一致"
    static let inconsistentSpread = 1.0

    /// 中位数：个别锚点偏差很大时不会把结果拉偏；两个锚点时等于平均
    static func median(_ xs: [Double]) -> Double {
        let sorted = xs.sorted()
        guard !sorted.isEmpty else { return 0 }
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }

    static func offsets(people: [Person], anchors: Set<UUID>) -> [CalibrationOffset] {
        let cal = Calendar.current
        // 评分人 → 锚点 → 日期 → 当天的分数
        var data: [String: [UUID: [Date: [Double]]]] = [:]
        for p in people where anchors.contains(p.id) {
            for e in p.entries {
                let day = cal.startOfDay(for: e.date)
                data[e.rater ?? "", default: [:]][p.id, default: [:]][day, default: []].append(e.score)
            }
        }

        var result: [CalibrationOffset] = []
        for (rater, perAnchor) in data {
            // 参照值：该评分人给这个锚点打过的所有分的平均。只在一天被评过的锚点没法比较，跳过
            var refs: [UUID: Double] = [:]
            for (id, days) in perAnchor where days.count >= 2 {
                let all = days.values.flatMap { $0 }
                refs[id] = all.reduce(0, +) / Double(all.count)
            }
            var diffsByDay: [Date: [Double]] = [:]
            for (id, ref) in refs {
                for (day, scores) in perAnchor[id] ?? [:] {
                    let dayMean = scores.reduce(0, +) / Double(scores.count)
                    diffsByDay[day, default: []].append(ref - dayMean)
                }
            }
            for (day, diffs) in diffsByDay {
                let raw = median(diffs)
                let spread = (diffs.max() ?? 0) - (diffs.min() ?? 0)
                result.append(CalibrationOffset(rater: rater, day: day,
                                                offset: min(max(raw, -maxOffset), maxOffset),
                                                anchorCount: diffs.count,
                                                spread: spread))
            }
        }
        return result.sorted { ($0.day, $0.rater) > ($1.day, $1.rater) }
    }

    /// 把校准量加到对应评分人、对应日期的每条记录上（结果夹在 0–10 之间）
    static func apply(people: [Person], offsets: [CalibrationOffset]) -> [Person] {
        guard !offsets.isEmpty else { return people }
        let cal = Calendar.current
        var lookup: [String: Double] = [:]
        for o in offsets { lookup[o.id] = o.offset }

        return people.map { p -> Person in
            var q = p
            q.entries = p.entries.map { e -> ScoreEntry in
                let key = (e.rater ?? "") + "|" + String(cal.startOfDay(for: e.date).timeIntervalSince1970)
                guard let off = lookup[key] else { return e }
                return ScoreEntry(id: e.id, date: e.date, score: min(max(e.score + off, 0), 10),
                                  dims: e.dims, note: e.note, rater: e.rater)
            }
            return q
        }
    }
}
