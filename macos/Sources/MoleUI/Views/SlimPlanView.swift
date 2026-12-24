import SwiftUI

struct SlimPlanView: View {
    let plan: SlimPlan
    let selection: Set<Int>
    let onToggle: (Int) -> Void
    let onSelectAll: () -> Void
    let onClear: () -> Void

    private var selectedBytes: Double {
        plan.candidateList
            .filter { selection.contains($0.index) }
            .reduce(0) { $0 + max(0, $1.sizeBytes ?? 0) }
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Label("\(plan.candidateList.count) 个可瘦身应用", systemImage: "scissors")
                        .font(.callout)
                        .fontWeight(.medium)
                    Spacer()
                    if selection.isEmpty {
                        Text("未选择")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("已选 \(selection.count) 个 · 可移除 \(MetricFormat.bytes(selectedBytes))")
                            .font(.caption)
                            .monospacedDigit()
                    }
                }

                HStack(spacing: 8) {
                    Button("全选") { onSelectAll() }
                        .controlSize(.small)
                        .disabled(plan.candidateList.isEmpty)
                    Button("清除选择") { onClear() }
                        .controlSize(.small)
                        .disabled(selection.isEmpty)
                    Spacer()
                    Text("原应用会移入废纸篓")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if let message = plan.applyBlockMessage {
                    Label(message, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }

                Divider()

                if plan.candidateList.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "checkmark.circle")
                            .font(.title2)
                            .foregroundStyle(.green)
                        Text("没有需要瘦身的应用")
                            .font(.headline)
                        Text("没有发现带可移除 Intel 代码的通用应用。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(plan.candidateList) { candidate in
                                let selected = selection.contains(candidate.index)
                                Button {
                                    onToggle(candidate.index)
                                } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                                            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                                            .font(.title3)
                                            .frame(width: 22)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(candidate.displayName)
                                                .font(.callout)
                                                .lineLimit(1)
                                            Text(candidate.path)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                                .help(candidate.path)
                                        }
                                        Spacer(minLength: 8)
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(MetricFormat.bytes(candidate.sizeBytes))
                                                .font(.callout)
                                                .monospacedDigit()
                                            if let team = candidate.teamID, !team.isEmpty {
                                                Text("Team \(team)")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 4)
                                    .contentShape(Rectangle())
                                    .background(
                                        selected ? Color.accentColor.opacity(0.08) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6)
                                    )
                                }
                                .buttonStyle(.plain)
                                Divider()
                            }
                        }
                    }
                }

                Text("瘦身会先在副本上移除 Intel 代码，只有通过代码签名与 Gatekeeper 校验后才替换原应用。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let fingerprint = plan.planFingerprint, !fingerprint.isEmpty {
                    Text("计划指纹 \(fingerprint.prefix(12))…")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .help(fingerprint)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
