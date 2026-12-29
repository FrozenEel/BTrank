//
//  QuantLabView.swift
//  BTrank
//
//  量化实验室：凭感觉给一批人排名，对比各维度和公式总分，记录每次的变化，并可导出长图分享。
//

import SwiftUI

// MARK: - 入口页：新建、历史、进步、评分人一致度

struct QuantLabView: View {
    @ObservedObject var viewModel: ScoreViewModel
    @State private var showBuilder = false

    private var chronological: [LabBatch] {
        viewModel.batches.sorted { $0.date < $1.date }
    }

    private var anchorSummary: String {
        let names = viewModel.anchorIDs.compactMap { id in
            viewModel.people.first { $0.id == id }?.name
        }
        return names.isEmpty ? "未设置" : names.joined(separator: "、")
    }

    var body: some View {
        let history = chronological.compactMap { $0.metrics.formulaRho }

        List {
            Section {
                Text("凭感觉给一批人排个顺序，看看公式总分和你的直觉差多远，哪个维度最影响你的判断。人数至少 6 个，最好 8–10 个。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    showBuilder = true
                } label: {
                    Label("新建一次排名", systemImage: "plus.circle")
                }
                .disabled(viewModel.labCandidates.count < 6)
                if viewModel.labCandidates.count < 6 {
                    Text("榜单里有各项评分的人还不到 6 个，先多评几个人")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            if history.count >= 2 {
                Section("进步记录：公式与直觉的一致度") {
                    TrendLine(values: history)
                        .frame(height: 90)
                        .padding(.vertical, 4)
                    if let last = history.last, let prev = history.dropLast().last {
                        Text(String(format: "%.2f → %.2f（%@%.2f）", prev, last, last >= prev ? "+" : "−", abs(last - prev)))
                            .font(.subheadline.monospacedDigit())
                    }
                    Text("1 = 公式排名和你的直觉完全一致，0 = 没关系。每次记录都是当时的快照。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("历史记录") {
                if viewModel.batches.isEmpty {
                    Text("还没有记录").foregroundStyle(.secondary)
                }
                ForEach(chronological.reversed()) { batch in
                    NavigationLink {
                        BatchDetailView(viewModel: viewModel, batchID: batch.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(batch.date.formatted(date: .abbreviated, time: .shortened))
                                Text("\(batch.items.count) 人")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(batch.metrics.formulaRho.map { String(format: "%.2f", $0) } ?? "—")
                                .font(.headline.monospacedDigit())
                        }
                    }
                }
                .onDelete { offsets in
                    let list = Array(chronological.reversed())
                    let ids = offsets.map { list[$0].id }
                    viewModel.batches.removeAll { ids.contains($0.id) }
                }
            }

            Section("锚点校准") {
                NavigationLink {
                    AnchorSettingsView(viewModel: viewModel)
                } label: {
                    HStack {
                        Text("锚点")
                        Spacer()
                        Text(anchorSummary)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Toggle("榜单和实验室使用校准分", isOn: $viewModel.useCalibration)
                    .disabled(viewModel.anchorIDs.isEmpty)
                Text("用几个固定的人当标准，修正你某一天打分整体偏高或偏低。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("评分人一致性") {
                let pairs = RaterAgreement.pairs(people: viewModel.people)
                if pairs.isEmpty {
                    Text("在输入页填「评分人」，不同的人给同一批人打分后，这里会显示他们的一致程度。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(pairs) { pair in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("\(pair.a) × \(pair.b)")
                            Spacer()
                            Text(pair.rho.map { String(format: "%.2f", $0) } ?? "—")
                                .font(.headline.monospacedDigit())
                        }
                        Text(pair.n < 6
                             ? "共同评分 \(pair.n) 人，不足 6 人，仅供参考"
                             : "共同评分 \(pair.n) 人")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("量化实验室")
        .sheet(isPresented: $showBuilder) {
            NavigationStack {
                BatchBuilderView(viewModel: viewModel)
            }
        }
    }
}

// MARK: - 新建批次：挑人 + 拖动排序（自己实现拖动，不依赖系统编辑模式）

struct BatchBuilderView: View {
    @ObservedObject var viewModel: ScoreViewModel
    @Environment(\.dismiss) private var dismiss
    /// 已选的人，按心里的排名从前到后
    @State private var selected: [Person] = []
    /// 正在被拖动的人、开始拖动时的位置、手指累计移动的距离
    @State private var dragID: UUID?
    @State private var dragStartIndex = 0
    @State private var dragTranslation: CGFloat = 0

    private let rowHeight: CGFloat = 52

    private var candidates: [Person] {
        let chosen = Set(selected.map(\.id))
        return viewModel.labCandidates.filter { !chosen.contains($0.id) }
    }

    private func currentIndex(of id: UUID) -> Int? {
        selected.firstIndex { $0.id == id }
    }

    /// 按住手柄上下拖：手指每越过一行，就和相邻的人换一次位置
    private func dragGesture(for person: Person) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                if dragID == nil {
                    dragID = person.id
                    dragStartIndex = currentIndex(of: person.id) ?? 0
                }
                guard dragID == person.id, let current = currentIndex(of: person.id) else { return }
                dragTranslation = value.translation.height
                let raw = dragStartIndex + Int((dragTranslation / rowHeight).rounded())
                let target = min(max(raw, 0), selected.count - 1)
                if target != current {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        selected.move(fromOffsets: IndexSet(integer: current),
                                      toOffset: target > current ? target + 1 : target)
                    }
                }
            }
            .onEnded { _ in
                withAnimation(.easeInOut(duration: 0.15)) {
                    dragID = nil
                    dragTranslation = 0
                }
            }
    }

    private func selectedRow(_ person: Person) -> some View {
        let index = currentIndex(of: person.id) ?? 0
        let isDragging = dragID == person.id
        return HStack(spacing: 12) {
            Button {
                withAnimation { selected.removeAll { $0.id == person.id } }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.red)
            }
            .buttonStyle(.borderless)

            Text("\(index + 1)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .leading)
            Text(person.name)
            Spacer()
            Image(systemName: "line.3.horizontal")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 56, height: rowHeight)
                .contentShape(Rectangle())
                .highPriorityGesture(dragGesture(for: person))
        }
        .padding(.leading, 16)
        .frame(height: rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isDragging ? Color(.tertiarySystemGroupedBackground) : Color.clear)
                .shadow(color: .black.opacity(isDragging ? 0.2 : 0), radius: 6, y: 2)
        )
        .offset(y: isDragging ? dragTranslation - CGFloat(index - dragStartIndex) * rowHeight : 0)
        .zIndex(isDragging ? 1 : 0)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("我心里的排名（第 1 = 最好，按住右侧三条线上下拖动，点红色减号移除）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)

                VStack(spacing: 0) {
                    if selected.isEmpty {
                        Text("从下面点人加入")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: rowHeight)
                    }
                    ForEach(selected) { person in
                        selectedRow(person)
                        if person.id != selected.last?.id {
                            Divider().padding(.leading, 56)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemGroupedBackground)))

                if selected.count < 6 {
                    Text("至少选 6 个人")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                } else if selected.count < 8 {
                    Text("人数偏少，结果参考价值有限，最好 8–10 个人")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 16)
                }

                Text("候选（点一下加入）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)

                VStack(spacing: 0) {
                    ForEach(candidates) { person in
                        Button {
                            withAnimation { selected.append(person) }
                        } label: {
                            HStack {
                                Text(person.name)
                                Spacer()
                                Image(systemName: "plus.circle")
                            }
                            .padding(.horizontal, 16)
                            .frame(height: rowHeight)
                            .contentShape(Rectangle())
                        }
                        if person.id != candidates.last?.id {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemGroupedBackground)))
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("新建排名")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("保存") {
                    viewModel.batches.append(viewModel.makeBatch(from: selected))
                    dismiss()
                }
                .disabled(selected.count < 6)
            }
        }
    }
}

// MARK: - 批次详情

struct BatchDetailView: View {
    @ObservedObject var viewModel: ScoreViewModel
    let batchID: UUID
    @State private var showShare = false

    var body: some View {
        if let batch = viewModel.batches.first(where: { $0.id == batchID }) {
            content(batch)
        } else {
            Text("该记录已删除")
                .foregroundStyle(.secondary)
        }
    }

    /// 到这个批次为止，公式与直觉一致度的变化
    private func history(upTo batch: LabBatch) -> [Double] {
        viewModel.batches
            .filter { $0.date <= batch.date }
            .sorted { $0.date < $1.date }
            .compactMap { $0.metrics.formulaRho }
    }

    @ViewBuilder
    private func content(_ batch: LabBatch) -> some View {
        let m = batch.metrics

        List {
            Section("公式总分 × 我心里的排名") {
                HStack {
                    Text(m.formulaRho.map { String(format: "%.2f", $0) } ?? "—")
                        .font(.largeTitle.bold().monospacedDigit())
                    Spacer()
                    Text(m.note(for: m.formulaRho))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                ICBar(value: m.formulaRho)
                Text("1 = 完全一致，0 = 没关系，负数 = 相反。\(m.n) 个人时，要超过 \(String(format: "%.2f", m.critical)) 才能和巧合区分开。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("各维度 × 我心里的排名") {
                ForEach(Dimension.allCases, id: \.rawValue) { d in
                    let ic = m.dimIC[d.rawValue]
                    HStack(spacing: 8) {
                        Text(d.title)
                            .frame(width: 40, alignment: .leading)
                        ICBar(value: ic)
                        Text(ic.map { String(format: "%.2f", $0) } ?? "—")
                            .font(.callout.monospacedDigit())
                            .frame(width: 48, alignment: .trailing)
                        Text(String(format: "权重 %.0f%%", m.weights[d.rawValue] * 100))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 62, alignment: .trailing)
                    }
                }
                Text("相关高、权重低，说明你其实更看重这一项；相关低、权重高，说明公式比你的直觉更看重它。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("我的排名 / 公式排名") {
                ForEach(Array(batch.items.enumerated()), id: \.element.id) { index, item in
                    HStack {
                        Text("\(index + 1)")
                            .font(.headline.monospacedDigit())
                            .frame(width: 30, alignment: .leading)
                        Text(item.name)
                        Spacer()
                        Text("公式第 \(String(format: "%g", m.formulaRanks[index])) 名")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(batch.date.formatted(date: .abbreviated, time: .omitted))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showShare = true
                } label: {
                    Label("分享长图", systemImage: "square.and.arrow.up")
                }
            }
        }
        .sheet(isPresented: $showShare) {
            LabSharePreview(batch: batch, history: history(upTo: batch))
        }
    }
}

// MARK: - 小图形：相关系数条、趋势线

/// −1…1 的横条：中线为 0，向右为正，向左为负
struct ICBar: View {
    let value: Double?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.gray.opacity(0.15))
                    .frame(height: 8)
                if let v = value {
                    let half = w / 2
                    let len = max(half * CGFloat(min(abs(v), 1)), 2)
                    Capsule()
                        .fill(v >= 0 ? Color.accentColor : Color.orange)
                        .frame(width: len, height: 8)
                        .offset(x: v >= 0 ? half : half - len)
                }
                Rectangle()
                    .fill(Color.gray.opacity(0.5))
                    .frame(width: 1, height: 12)
                    .offset(x: w / 2)
            }
            .frame(height: geo.size.height)
        }
        .frame(height: 12)
    }
}

/// 折线：values 在 −1…1 之间，虚线为 0
struct TrendLine: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pts: [CGPoint] = values.enumerated().map { pair in
                let x = values.count > 1 ? w * CGFloat(pair.offset) / CGFloat(values.count - 1) : w / 2
                let clamped = min(max(pair.element, -1), 1)
                let y = h * (1 - CGFloat((clamped + 1) / 2))
                return CGPoint(x: x, y: y)
            }
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h / 2))
                    p.addLine(to: CGPoint(x: w, y: h / 2))
                }
                .stroke(Color.gray.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3]))

                Path { p in
                    if let first = pts.first {
                        p.move(to: first)
                        for q in pts.dropFirst() { p.addLine(to: q) }
                    }
                }
                .stroke(Color.accentColor, lineWidth: 2)

                ForEach(Array(pts.enumerated()), id: \.offset) { item in
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 7, height: 7)
                        .position(item.element)
                }
            }
        }
    }
}

// MARK: - 分享长图

struct LabExportCard: View {
    let batch: LabBatch
    let history: [Double]
    let hideNames: Bool

    var body: some View {
        let m = batch.metrics

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("BTrank 量化实验室")
                    .font(.title.bold())
                Text("\(batch.date.formatted(date: .abbreviated, time: .omitted)) · 共 \(m.n) 人")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("公式总分 × 我心里的排名")
                    .font(.subheadline.bold())
                HStack {
                    Text(m.formulaRho.map { String(format: "%.2f", $0) } ?? "—")
                        .font(.largeTitle.bold().monospacedDigit())
                    Spacer()
                    Text(m.note(for: m.formulaRho))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ICBar(value: m.formulaRho)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.08)))

            VStack(alignment: .leading, spacing: 10) {
                Text("各维度 × 我心里的排名")
                    .font(.subheadline.bold())
                ForEach(Dimension.allCases, id: \.rawValue) { d in
                    let ic = m.dimIC[d.rawValue]
                    HStack(spacing: 8) {
                        Text(d.title)
                            .font(.callout)
                            .frame(width: 38, alignment: .leading)
                        ICBar(value: ic)
                        Text(ic.map { String(format: "%.2f", $0) } ?? "—")
                            .font(.callout.monospacedDigit())
                            .frame(width: 44, alignment: .trailing)
                        Text(String(format: "权重%.0f%%", m.weights[d.rawValue] * 100))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.08)))

            if history.count >= 2 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("进步记录（共 \(history.count) 次）")
                        .font(.subheadline.bold())
                    TrendLine(values: history)
                        .frame(height: 70)
                    Text("公式与直觉的一致度变化")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.08)))
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("我心里的排名")
                    .font(.subheadline.bold())
                ForEach(Array(batch.items.enumerated()), id: \.element.id) { index, item in
                    HStack {
                        Text("\(index + 1)")
                            .font(.callout.bold().monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(rankColor(index)))
                        Text(hideNames ? "人物 \(index + 1)" : item.name)
                            .font(.callout)
                        Spacer()
                        Text("公式第 \(String(format: "%g", m.formulaRanks[index])) 名")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.gray.opacity(0.08)))

            Text("仅供娱乐 · 样本少时结果只能参考")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 390)
        .background(Color.white)
    }

    private func rankColor(_ index: Int) -> Color {
        switch index {
        case 0: return .orange
        case 1: return .gray
        case 2: return .brown
        default: return .pink.opacity(0.7)
        }
    }
}

struct LabSharePreview: View {
    let batch: LabBatch
    let history: [Double]
    @Environment(\.dismiss) private var dismiss
    @State private var hideNames = true
    @State private var showShareSheet = false

    var body: some View {
        let image = render()

        NavigationStack {
            ScrollView {
                Toggle("隐藏姓名（用「人物 1、2…」代替）", isOn: $hideNames)
                    .padding(.horizontal)
                    .padding(.top)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding()
                }
            }
            .navigationTitle("预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showShareSheet = true
                    } label: {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                    .disabled(image == nil)
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let image {
                    ShareSheet(items: [image])
                        .presentationDetents([.medium, .large])
                }
            }
        }
    }

    @MainActor
    private func render() -> UIImage? {
        let card = LabExportCard(batch: batch, history: history, hideNames: hideNames)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        return renderer.uiImage
    }
}
