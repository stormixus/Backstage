import BackUI
import SwiftUI
import Combine

struct ContentView: View {
    @Bindable var portal: Portal
    @State private var selection: String? = "홈"
    @State private var query = ""
    @State private var filter: Status?
    @State private var columns = NavigationSplitViewVisibility.all
    @Environment(\.scenePhase) private var phase

    @FocusState private var focus: PortalFocus?
    @AccessibilityFocusState(for: .voiceOver) private var spokenFocus: PortalFocus?
    @State private var searchRequested = false

    private func focusSearch() {
        searchRequested = false
        focus = .search
        if NSWorkspace.shared.isVoiceOverEnabled { spokenFocus = .search }
    }

    var results: [Entry] {
        portal.entries.filter {
            (filter == nil || filter == $0.status) &&
            (query.isEmpty || ($0.id + " " + $0.product.category).localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $selection) {
                Label("홈", systemImage: "house").tag("홈")
                Label("모든 앱", systemImage: "square.grid.2x2").tag("모든 앱")
                Label("앱 묶음", systemImage: "square.stack").tag("앱 묶음")
                Label("앱 연동", systemImage: "arrow.triangle.branch").tag("앱 연동")
                Label("작업 기록", systemImage: "clock.arrow.circlepath").tag("작업 기록")
                Label("업데이트", systemImage: "arrow.down.circle").tag("업데이트")
                Section("내 앱") {
                    ForEach(portal.entries) { entry in
                        HStack {
                            AppIcon(entry: entry, size: 23)
                            Text(entry.id)
                            Spacer()
                            if entry.status == .running { RunningDot() }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(entry.id)
                        .accessibilityValue(entry.spokenStatus)
                        .tag(entry.id)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 208, max: 260)
            .navigationTitle("Backstage")
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let entry = portal.entries.first(where: { $0.id == selection }) {
                        AppDetail(entry: entry)
                    } else if selection == "앱 묶음" {
                        LaunchGroupsView()
                    } else if selection == "앱 연동" {
                        WorkflowView()
                    } else if selection == "작업 기록" {
                        ActivityView()
                    } else if selection == "업데이트" {
                        Releases(entries: portal.entries)
                    } else if selection == "모든 앱" {
                        HStack {
                            TextField("앱 이름 또는 기능 검색", text: $query)
                                .textFieldStyle(.roundedBorder)
                                .focused($focus, equals: .search)
                                .accessibilityFocused($spokenFocus, equals: .search)
                                .onAppear { if searchRequested { focusSearch() } }
                            Picker("상태", selection: $filter) {
                                Text("전체").tag(nil as Status?)
                                ForEach(Status.allCases, id: \.self) { Text($0.rawValue).tag(Optional($0)) }
                            }.fixedSize()
                                .focused($focus, equals: .filter)
                                .accessibilityFocused($spokenFocus, equals: .filter)
                        }
                        if results.isEmpty {
                            ContentUnavailableView("일치하는 앱이 없습니다", systemImage: "magnifyingglass")
                                .frame(maxWidth: .infinity)
                        } else { rows(results) }
                    } else {
                        Overview(entries: portal.entries)
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("앱 현황").font(.title2.bold())
                                Spacer()
                                SuiteButtons()
                                Button("모든 앱 보기") { selection = "모든 앱" }.buttonStyle(.link)
                            }
                            rows(portal.entries)
                        }
                    }
                }
                .frame(maxWidth: 880)
                .padding(28).frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                if let progress = portal.progress { BatchBar(progress: progress) }
            }
            .id(selection)
            .navigationTitle(selection ?? "홈")
            .toolbar {
                Button("앱 검색", systemImage: "magnifyingglass") {
                    if selection == "모든 앱" { focusSearch() }
                    else {
                        searchRequested = true
                        selection = "모든 앱"
                    }
                }.keyboardShortcut("f").help("앱 검색 (⌘F)")
                Button("새로고침", systemImage: "arrow.clockwise") { Task { await portal.refresh() } }
                    .keyboardShortcut("r").help("새로고침 (⌘R)")
            }
        }
        .environment(portal)
        .onChange(of: results.map(\.id)) { before, after in
            guard selection == "모든 앱", phase == .active, filter != nil,
                  portal.confirmation == nil, portal.problem == nil else { return }
            if let target = focus?.replacement(before: before, after: after) {
                focus = target
            }
            if let target = spokenFocus?.replacement(before: before, after: after) {
                spokenFocus = target
            }
        }
        .onAppear { portal.startMonitoring() }
        .task(id: phase) {
            guard phase != .background else { return }
            while !Task.isCancelled {
                await portal.sampleUsage()
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
        .onChange(of: phase) { _, newPhase in
            if newPhase == .active { Task { await portal.refresh() } }
        }
        .alert("앱 관리", isPresented: Binding(get: { portal.problem != nil }, set: { if !$0 { portal.problem = nil } })) {
            Button("확인") { portal.problem = nil }
        } message: { Text(portal.problem ?? "") }
        .alert("\(portal.confirmation?.title ?? "") · \(portal.confirmation?.action.rawValue ?? "")", isPresented: Binding(
            get: { portal.confirmation != nil }, set: { if !$0 { portal.confirmation = nil } }
        ), presenting: portal.confirmation) { plan in
            Button("\(plan.targets.count)개 \(plan.action.rawValue)", role: plan.action == .start ? nil : .destructive) { portal.run(plan) }
            Button("취소", role: .cancel) {}
        } message: { plan in Text(plan.preview) }
    }

    func rows(_ entries: [Entry]) -> some View {
        VStack(spacing: 0) {
            ForEach(entries) { entry in
                HStack(spacing: 14) {
                    Button { selection = entry.id } label: {
                        HStack(spacing: 12) {
                            AppIcon(entry: entry, size: 46)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.id).font(.headline)
                                Text(entry.product.category).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help("\(entry.id) 상세 보기")
                    .accessibilityLabel("\(entry.id), \(entry.product.category), \(entry.spokenStatus), 상세 보기")
                    .focused($focus, equals: .detail(entry.id))
                    .accessibilityFocused($spokenFocus, equals: .detail(entry.id))
                    ResourceLabel(entry: entry, compact: true)
                    StateLabel(entry: entry).frame(width: 90, alignment: .leading).accessibilityHidden(true)
                    AppControl(entry: entry).frame(width: 80)
                        .focused($focus, equals: .action(entry.id))
                        .accessibilityFocused($spokenFocus, equals: .action(entry.id))
                    Image(systemName: "chevron.right")
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                        .onTapGesture { selection = entry.id }
                        .accessibilityHidden(true)
                }.padding(.vertical, 11)
                if entry.id != entries.last?.id { Divider().padding(.leading, 58) }
            }
        }
        .padding(.horizontal, 18)
        .panel()
    }
}
