//
//  AnchorSettingsView.swift
//  BTrank
//
//  锚点设置：选锚点、查看每天的校准量。
//

import SwiftUI

struct AnchorSettingsView: View {
    @ObservedObject var viewModel: ScoreViewModel
    private let maxAnchors = 4

    private var sortedPeople: [Person] {
        viewModel.people.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    private func toggle(_ person: Person) {
        if let i = viewModel.anchorIDs.firstIndex(of: person.id) {
            viewModel.anchorIDs.remove(at: i)
        } else if viewModel.anchorIDs.count < maxAnchors {
            viewModel.anchorIDs.append(person.id)
        }
    }

    var body: some View {
        let offsets = viewModel.calibrationOffsets

        List {
            Section {
                Text("每次评分时，先给锚点也打一次分。App 把这次给锚点的分，和你平时给他们打的平均分比：这天打低了，当天（同一个评分人）所有评分就加上差值，打高了就减。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("只校准整体偏高 / 偏低，不拉伸尺度。锚点最好选你心里分数不会变的人，一个偏低一个偏高。每个锚点至少要在两个不同的日子被评分才起作用。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(sortedPeople) { person in
                    Button {
                        toggle(person)
                    } label: {
                        HStack {
                            Text(person.name)
                            Spacer()
                            if viewModel.anchorIDs.contains(person.id) {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } header: {
                Text("选择锚点（最多 \(maxAnchors) 个，已选 \(viewModel.anchorIDs.count) 个）")
            } footer: {
                if viewModel.anchorIDs.count == 1 {
                    Text("只有 1 个锚点，建议至少 2 个")
                }
            }

            Section("每天的校准量") {
                if offsets.isEmpty {
                    Text("还算不出来：锚点要在至少两个不同的日子被评分")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(offsets) { o in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(o.day.formatted(date: .abbreviated, time: .omitted)
                                 + (o.rater.isEmpty ? "" : " · \(o.rater)"))
                            Spacer()
                            Text(String(format: "%+.2f", o.offset))
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Text("（\(o.anchorCount) 个锚点）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if o.isInconsistent {
                            Text(String(format: "锚点不一致（分歧 %.1f），这天的校准不太可靠", o.spread))
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                if !offsets.isEmpty {
                    Text("+ 表示那天给锚点打得偏低，当天的评分会加上这个数；− 相反。多个锚点取中位数，单日最多调整 ±\(String(format: "%.1f", Calibration.maxOffset))。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("锚点")
        .navigationBarTitleDisplayMode(.inline)
    }
}
