import SwiftUI

struct OptimizePlanView: View {
    let plan: OptimizePlan

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                if let message = plan.applyBlockMessage {
                    Label(message, systemImage: "info.circle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 12) {
                    outcomeBadge("applied", color: .accentColor)
                    outcomeBadge("unchanged", color: .secondary)
                    outcomeBadge("skipped", color: .orange)
                    outcomeBadge("unavailable", color: .secondary)
                    outcomeBadge("attention", color: .orange)
                    outcomeBadge("failed", color: .red)
                    Spacer(minLength: 0)
                }

                Text("这是 Mole CLI 的只读扫描结果。实际运行时它会重新检查，并跳过当时不安全或不可用的任务。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let fingerprint = plan.planFingerprint, !fingerprint.isEmpty {
                    Text("计划指纹 \(fingerprint.prefix(12))…")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .help(fingerprint)
                }

                Divider()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(plan.tasks.enumerated()), id: \.element.id) { index, task in
                            OptimizeTaskRow(task: task)
                            if index < plan.tasks.count - 1 {
                                Divider()
                                    .padding(.vertical, 3)
                            }
                        }
                    }
                    .padding(.trailing, 6)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } label: {
            HStack {
                Label("优化计划", systemImage: "checklist")
                Spacer()
                Text("\(plan.taskCount) 项任务")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func outcomeBadge(_ outcome: String, color: Color) -> some View {
        let count = count(for: outcome)
        return HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text("\(outcomeTitle(outcome)) \(count)")
                .font(.caption)
                .foregroundStyle(count == 0 ? .secondary : .primary)
                .monospacedDigit()
        }
        .opacity(count == 0 ? 0.55 : 1)
    }

    private func count(for outcome: String) -> Int {
        if let summary = plan.summary {
            return summary.count(for: outcome)
        }
        return plan.tasks.filter { $0.normalizedOutcome == outcome }.count
    }

    private func outcomeTitle(_ outcome: String) -> String {
        switch outcome {
        case "applied": return "将执行"
        case "unchanged": return "无需处理"
        case "skipped": return "已跳过"
        case "unavailable": return "不可用"
        case "attention": return "需留意"
        case "failed": return "失败"
        default: return outcome
        }
    }
}

private struct OptimizeTaskRow: View {
    let task: OptimizeTaskPlan

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: task.outcomeSymbol)
                .foregroundStyle(outcomeColor)
                .frame(width: 18)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.displayName)
                    .font(.callout)
                    .fontWeight(.medium)
                if let description = task.description, !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            Text(task.outcomeLabel)
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(outcomeColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(outcomeColor.opacity(0.12), in: Capsule())
                .fixedSize()
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var outcomeColor: Color {
        switch task.normalizedOutcome {
        case "applied": return .accentColor
        case "unchanged": return .secondary
        case "skipped", "attention": return .orange
        case "failed": return .red
        default: return .secondary
        }
    }
}
