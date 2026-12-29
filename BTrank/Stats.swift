import Foundation

/// 简单统计工具
enum Stats {
    /// 名次，并列取平均名次
    static func ranks(_ x: [Double]) -> [Double] {
        let idx = x.indices.sorted { x[$0] < x[$1] }
        var r = [Double](repeating: 0, count: x.count)
        var i = 0
        while i < idx.count {
            var j = i
            while j + 1 < idx.count && x[idx[j + 1]] == x[idx[i]] { j += 1 }
            let avg = Double(i + j) / 2 + 1
            for k in i...j { r[idx[k]] = avg }
            i = j + 1
        }
        return r
    }

    static func pearson(_ a: [Double], _ b: [Double]) -> Double? {
        guard a.count == b.count, a.count >= 3 else { return nil }
        let n = Double(a.count)
        let ma = a.reduce(0, +) / n, mb = b.reduce(0, +) / n
        var c = 0.0, va = 0.0, vb = 0.0
        for i in a.indices {
            let da = a[i] - ma, db = b[i] - mb
            c += da * db; va += da * da; vb += db * db
        }
        guard va > 0, vb > 0 else { return nil }
        return c / (va * vb).squareRoot()
    }

    /// Spearman 秩相关：名次的 Pearson（并列取平均名次）
    static func spearman(_ a: [Double], _ b: [Double]) -> Double? {
        pearson(ranks(a), ranks(b))
    }

    /// 样本标准差
    static func stdDev(_ x: [Double]) -> Double? {
        guard x.count >= 2 else { return nil }
        let m = x.reduce(0, +) / Double(x.count)
        let v = x.map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(x.count - 1)
        return v.squareRoot()
    }

    /// Spearman 相关的 5% 双侧临界值：|ρ| 低于它，就无法和随机巧合区分。
    /// n ≤ 10 用查表值，n > 10 用 t 分布近似
    static func spearmanCritical(n: Int) -> Double {
        switch n {
        case ..<6: return 1
        case 6: return 0.886
        case 7: return 0.786
        case 8: return 0.738
        case 9: return 0.683
        case 10: return 0.648
        default:
            let df = Double(n - 2)
            let t = 1.96 + 2.4 / df
            return t / (df + t * t).squareRoot()
        }
    }
}
