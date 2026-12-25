import SwiftUI
struct AppIcon: View {
    let entry: Entry
    let size: CGFloat
    var body: some View {
        Group {
            if let install = entry.installation {
                Image(nsImage: NSWorkspace.shared.icon(forFile: install.url.path)).resizable()
            } else {
                Image(systemName: entry.status == .planned ? "macbook" : "app.dashed")
                    .font(.system(size: size * 0.53))
                    .foregroundStyle(.secondary)
                    .frame(width: size * 0.82, height: size * 0.82)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: size * 0.2))
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct RunningDot: View {
    var body: some View {
        Circle().fill(.green).frame(width: 7, height: 7).accessibilityHidden(true)
    }
}

struct StateLabel: View {
    let entry: Entry
    var body: some View {
        HStack(spacing: 7) {
            if entry.status == .running { RunningDot() }
            else { Circle().stroke(.tertiary, lineWidth: 1.5).frame(width: 7, height: 7) }
            Text(entry.status.rawValue).foregroundStyle(.secondary)
        }
    }
}

struct AppControl: View {
    let entry: Entry
    @Environment(Portal.self) var portal
    var body: some View {
        if portal.busy.contains(entry.id) {
            HStack { ProgressView().controlSize(.small); Text("처리 중").font(.caption) }
        } else if entry.legacy {
            Text("구버전").foregroundStyle(.secondary)
        } else if entry.status == .ready {
            Button("실행") { portal.perform(entry) }.buttonStyle(.borderedProminent).frame(minWidth: 62)
                .accessibilityLabel("\(entry.id) 실행")
        } else if entry.status == .running {
            Button("종료") { portal.request(.stop, entry: entry) }
                .disabled(!entry.canStop).accessibilityLabel("\(entry.id) 종료")
        } else {
            Text("—").foregroundStyle(.tertiary).accessibilityHidden(true)
        }
    }
}

struct Overview: View {
    let entries: [Entry]
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("Backstage").font(.system(size: 34, weight: .bold, design: .rounded))
                HStack(spacing: 9) {
                    RunningDot()
                    Text("실행 중 \(entries.filter { $0.status == .running }.count)개")
                    Text("·").opacity(0.6)
                    Text("설치됨 \(entries.filter { $0.installation != nil }.count)개")
                    Text("·").opacity(0.6)
                    Text("전체 \(entries.count)개")
                }.font(.body.weight(.medium))
            }
            Spacer()
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 92, weight: .medium))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .cyan, .white.opacity(0.55))
                .shadow(color: .indigo.opacity(0.6), radius: 12, y: 8)
                .padding(.trailing, 18).accessibilityHidden(true)
        }
        .foregroundStyle(.white).padding(.horizontal, 30).frame(height: 148)
        .background(LinearGradient(colors: [Color(red: 0.12, green: 0.12, blue: 0.32), .indigo,
                                            Color(red: 0.27, green: 0.56, blue: 0.98)],
                                   startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 22))
    }
}
