//
//  QuantLab.swift
//  BTrank
//
//  量化实验室的数据与计算：
//  - 心里的排名（批次）与各维度 / 公式总分的 Spearman 相关（Rank IC）
//  - 不同评分人之间的一致度
//

import Foundation

/// 批次里的一个人（保存当时的快照，之后榜单怎么变都不影响这次记录）
struct LabItem: Codable, Identifiable {
    let personID: UUID
    let name: String
    /// 当时的平均总分（公式算出来的）
    let score: Double
    /// 当时的各维度平均分：颜值、身材、穿搭、气质、性格
    let dims: [Double]

    var id: UUID { personID }
}

/// 一次"凭感觉排名"。items 按用户心里的排名从前到后排列（第 1 个 = 最好）
struct LabBatch: Identifiable, Codable {
    let id: UUID
    let date: Date
    let items: [LabItem]

    var metrics: LabMetrics { LabMetrics(items: items) }
}

/// 一个批次的统计结果
struct LabMetrics {
    let n: Int
    /// 每个维度与心里排名的 Spearman（无法计算时为 nil）
    let dimIC: [Double?]
    /// 公式里各维度的权重（用这批人的颜值平均分判断）
    let weights: [Double]
    /// 公式总分与心里排名的 Spearman
    let formulaRho: Double?
    /// 5% 显著的临界值
    let critical: Double
    /// 公式总分的名次（1 = 最高，并列取平均）
    let formulaRanks: [Double]

    init(items: [LabItem]) {
        n = items.count
        // 心里的排名越靠前，数值越大，这样相关为正 = 方向一致
        let gut = (0..<items.count).map { Double(items.count - $0) }
        dimIC = Dimension.allCases.map { d in
            Stats.spearman(items.map { $0.dims[d.rawValue] }, gut)
        }
        formulaRho = Stats.spearman(items.map(\.score), gut)
        let meanBeauty = items.isEmpty
            ? 5
            : items.map { $0.dims[Dimension.base.rawValue] }.reduce(0, +) / Double(items.count)
        weights = ScoreEngine.weights(beauty: meanBeauty)
        critical = Stats.spearmanCritical(n: items.count)
        formulaRanks = Stats.ranks(items.map { -$0.score })
    }

    /// 一句话解读
    func note(for r: Double?) -> String {
        guard let r else { return "没有区分度，算不出来" }
        if n < 6 { return "人数太少，仅供参考" }
        if abs(r) >= critical { return r > 0 ? "明显一致" : "明显相反" }
        return "还不能下结论，可能只是巧合"
    }
}

// MARK: - 评分人一致度

struct RaterPair: Identifiable {
    let a: String
    let b: String
    /// 两人都评过的人数
    let n: Int
    let rho: Double?

    var id: String { a + "|" + b }
}

enum RaterAgreement {
    /// 每两位评分人：对共同评过的人，各自的平均分排名有多一致
    static func pairs(people: [Person]) -> [RaterPair] {
        var perRater: [String: [UUID: Double]] = [:]
        for p in people {
            for m in p.raterMeans {
                perRater[m.name, default: [:]][p.id] = m.mean
            }
        }
        let names = perRater.keys.sorted()
        var result: [RaterPair] = []
        for i in 0..<names.count {
            for j in (i + 1)..<names.count {
                let a = perRater[names[i]] ?? [:]
                let b = perRater[names[j]] ?? [:]
                let common = Set(a.keys).intersection(b.keys).sorted { $0.uuidString < $1.uuidString }
                let xs = common.compactMap { a[$0] }
                let ys = common.compactMap { b[$0] }
                result.append(RaterPair(a: names[i], b: names[j], n: common.count,
                                        rho: Stats.spearman(xs, ys)))
            }
        }
        return result
    }
}
