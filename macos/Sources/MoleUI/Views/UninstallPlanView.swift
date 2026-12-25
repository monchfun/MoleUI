import SwiftUI

struct PlannedApplicationView: View {
    let app: UninstallPlannedApplication
    let appIndex: Int
    let selectedPersonalIndices: Set<Int>
    let onTogglePersonal: (Int, Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !statusBadges.isEmpty {
                HStack(spacing: 6) {
                    ForEach(statusBadges, id: \.0) { item in
                        Label(item.0, systemImage: item.1)
                            .font(.caption2)
                            .foregroundStyle(item.2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(item.2.opacity(0.1), in: Capsule())
                    }
                }
            }

            if let path = app.path, !path.isEmpty {
                plannedRow(icon: "app.badge", color: .green, path: path, suffix: "应用本体")
            }

            if !app.automaticPaths.isEmpty {
                fileGroup(
                    title: "自动发现的残留",
                    icon: "doc.on.doc",
                    color: .secondary,
                    paths: app.automaticPaths
                )
            }

            if !app.personalPaths.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Label("个人数据", systemImage: "person.crop.circle")
                            .font(.caption)
                            .fontWeight(.semibold)
                        Spacer()
                        let selectedCount = app.personalPaths.enumerated().filter { offset, item in
                            selectedPersonalIndices.contains(item.index ?? offset)
                        }.count
                        Text("\(selectedCount) / \(app.personalPaths.count) 已选")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(app.personalPaths.enumerated()), id: \.element.id) { offset, item in
                        let index = item.index ?? offset
                        let selected = selectedPersonalIndices.contains(index)
                        Toggle(isOn: Binding(get: { selected }, set: { _ in
                            onTogglePersonal(appIndex, index)
                        })) {
                            plannedRow(
                                path: item.path,
                                suffix: selected ? "将移除" : "保留"
                            )
                            .contentShape(Rectangle())
                        }
                        .toggleStyle(.checkbox)
                    }
                    Text("点按个人数据项可切换移除或保留；App 仅在能安全执行时允许调整。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !app.reviewOnlyPaths.isEmpty {
                DisclosureGroup("系统级残留（\(app.reviewOnlyPaths.count) 项，仅审阅不删除）") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(app.reviewOnlyPaths.enumerated()), id: \.offset) { _, path in
                            Text((path as NSString).abbreviatingWithTildeInPath)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            if !app.helperBundleIDs.isEmpty {
                DisclosureGroup("登录项辅助程序（\(app.helperBundleIDs.count) 个）") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(app.helperBundleIDs, id: \.self) { id in
                            Text(id)
                                .font(.caption)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.top, 4)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            ForEach(Array(app.notes.enumerated()), id: \.offset) { _, note in
                Label(note, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusBadges: [(String, String, Color)] {
        var badges: [(String, String, Color)] = []
        if app.isRunning == true {
            badges.append(("正在运行", "play.circle", .orange))
        }
        if app.needsAdmin == true || app.isHomebrewCask == true {
            badges.append(("需在终端处理", "lock.circle", .orange))
        }
        if app.hasSensitiveData == true {
            badges.append(("包含个人数据", "lock.shield", .secondary))
        }
        return badges
    }

    private func plannedRow(icon: String? = nil, color: Color = .secondary, path: String, suffix: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let icon {
                Image(systemName: icon)
                    .foregroundStyle(color)
                    .frame(width: 14)
            }
            Text((path as NSString).abbreviatingWithTildeInPath)
                .font(.caption)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(suffix)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private func fileGroup(
        title: String,
        icon: String,
        color: Color,
        paths: [String]
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("\(title)（\(paths.count)）", systemImage: icon)
                .font(.caption)
                .fontWeight(.semibold)
            ForEach(paths, id: \.self) { path in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(color)
                        .frame(width: 14)
                    Text((path as NSString).abbreviatingWithTildeInPath)
                        .font(.caption)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
