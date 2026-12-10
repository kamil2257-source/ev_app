import SwiftUI
import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound, .list] }
}
@main
@MainActor
struct ElektrovoltApp: App {
    @AppStorage("ev-light-mode") private var lightMode = false
    init() {
        UITableView.appearance().backgroundColor = UIColor.systemBackground
        UICollectionView.appearance().backgroundColor = UIColor.systemBackground
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = UIColor.systemBackground
        nav.titleTextAttributes = [.font: BrandFont.bold(19)]
        nav.largeTitleTextAttributes = [.font: BrandFont.bold(32)]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UIBarButtonItem.appearance().setTitleTextAttributes([.font: BrandFont.regular(16)], for: .normal)
        UITabBarItem.appearance().setTitleTextAttributes([.font: BrandFont.regular(11)], for: .normal)
    }
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView().font(BrandFont.body).preferredColorScheme(lightMode ? .light : .dark).environmentObject(store).environmentObject(store.cloud).environment(\.locale, Locale(identifier: "pl_PL"))
                .task { if !AppRelease.isUITesting { store.publishWidget(); store.cloud.start(); store.runWeeklyBackup() } }
                .onChange(of: phase) { _, next in
                    guard !AppRelease.isUITesting else { return }
                    if next == .active { store.clearBadge(); store.scheduleNotifications(); store.publishWidget(); store.cloud.start(); store.runWeeklyBackup() } else { store.cloud.stop() }
                }
        }
    }
}
struct RootView: View {
    @StateObject private var vaultGuard = VaultWindowGuard()
    @EnvironmentObject private var store: Store
    @AppStorage("workspace", store: AppRelease.preferences) private var rawWorkspace = Workspace.work.rawValue
    @State private var selectedTab = 0
    @State private var widgetTask: Record?
    @State private var widgetDetail: Record?
    @State private var widgetSetup = false
    @State private var showingFolders = false
    @State private var widgetList: WidgetListTarget?
    @State private var dashboardToken = UUID()
    private var workspace: Workspace { Workspace(rawValue: rawWorkspace) ?? .work }
    private var tint: Color { workspace.readableAccent }
    var body: some View {
        VStack(spacing: 0) {
            workspaceHeader
            workspaceTabs.id(rawWorkspace)
                .overlay(alignment: .bottomTrailing) {
                    // Logo EV app w tle — znak wodny, nie przechwytuje dotyku i nie trafia do VoiceOver.
                    Image("BrandLogo").resizable().scaledToFit().frame(width: 240).opacity(0.045)
                        .offset(x: 50, y: -70).allowsHitTesting(false).accessibilityHidden(true)
                }
        }
        .background(VaultWindowAnchor(guardState: vaultGuard).frame(width: 0, height: 0))
        .environmentObject(vaultGuard)
        .onAppear { vaultGuard.leaveVault = { selectedTab = 0 }; VaultFileSession.purgeInterruptedFiles() }
        .onChange(of: workspace == .home && selectedTab == 2) { _, selected in
            if !selected { vaultGuard.leave() }
        }
        .onChange(of: rawWorkspace) { _, _ in selectedTab = 0 }
        .onOpenURL { url in
            guard url.scheme == "elektrovolt", let route = WidgetRoute(url: url) else { return }
            if route.action == "widget-settings" { widgetSetup = true; return }
            rawWorkspace = route.workspace.rawValue
            if route.action == "folders" { showingFolders = route.workspace == .work; return }
            selectedTab = 0
            if route.action == "open" { widgetList = WidgetListTarget(workspace: route.workspace); return }
            if route.action == "task" { var entry = Record(); entry.workspace = route.workspace; widgetTask = entry }
            if let id = route.recordID, let entry = store.record(id), !entry.isHomeModuleRecord { rawWorkspace = entry.workspace.rawValue; widgetDetail = entry }
        }
        .sheet(isPresented: $widgetSetup) { NavigationStack { WidgetSettingsView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { widgetSetup = false } } } } }
        .sheet(isPresented: $showingFolders) { NavigationStack { FolderListView(workspace: workspace).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { showingFolders = false } } } } }
        .sheet(item: $widgetTask) { EditorView(initial: $0) }
        .sheet(item: $widgetList) { target in NavigationStack { RecordListView(workspace: target.workspace, kind: .task).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { widgetList = nil } } } } }
        .sheet(item: $widgetDetail) { item in NavigationStack { DetailView(id: item.id).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zamknij") { widgetDetail = nil } } } } }
        .tint(tint)
        .alert("Informacja", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
    }
    private var workspaceTabs: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { DashboardView(workspace: workspace) }.id(dashboardToken).tag(0).tabItem { Label("Pulpit", systemImage: "square.grid.2x2") }
            Group { if workspace == .work { NavigationStack { InstallationsView(workspace: workspace) } } else { NavigationStack { HomeFinanceView() } } }.tag(1).tabItem { Label(workspace == .work ? "Praca" : "Finanse", systemImage: workspace == .work ? "bolt.circle" : "banknote") }
            NavigationStack { PlannerCalendarView(workspace: workspace) }.tag(3).tabItem { Label("Kalendarz", systemImage: "calendar") }
            NavigationStack { NotebookView(workspace: workspace) }.tag(4).tabItem { Label("Notatnik", systemImage: "note.text") }
            Group {
                if workspace == .work {
                    NavigationStack { WorkHoursView() }
                } else {
                    NavigationStack { PasswordVaultView(isActive: workspace == .home && selectedTab == 2) }
                }
            }.tag(2).tabItem { Label(workspace == .work ? "Godziny" : "Sejf", systemImage: workspace == .work ? "clock" : "lock.shield") }
        }
    }
    private var workspaceHeader: some View {
        HStack(spacing: 16) {
            VStack(spacing: 3) {
                // Logo → pulpit od samej góry (nowy stos nawigacji przewija listę na początek).
                Button { selectedTab = 0; dashboardToken = UUID() } label: {
                    HStack(spacing: 5) { Image("BrandLogo").resizable().scaledToFit().frame(width: 34, height: 34); Text("EV app").font(BrandFont.headline.bold()).foregroundStyle(.primary) }
                        .frame(width: 112, height: 38).clipShape(RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel("EV app — pulpit").accessibilityIdentifier("brand-home")
                Text(AppRelease.version).font(BrandFont.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityLabel(AppRelease.name)
                    .accessibilityIdentifier("release-version")
            }
            HStack(spacing: 6) {
                ForEach(Workspace.allCases) { module in
                    Button { rawWorkspace = module.rawValue } label: {
                        Label(module.rawValue, systemImage: module == .home ? "house.fill" : "briefcase.fill")
                            .font(BrandFont.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 11)
                            .foregroundStyle(workspace == module ? Color.white : Color.primary)
                            .background(workspace == module ? module.color : Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).accessibilityAddTraits(workspace == module ? .isSelected : [])
                        .accessibilityIdentifier("workspace-" + module.rawValue)
                        .accessibilityValue(workspace == module ? "Wybrany" : "Niewybrany")
                }
            }

        }.padding(.horizontal).padding(.vertical, 8).background(.regularMaterial)
    }

}
/// Wiersz listy: pole wykonania obok (nie wewnątrz) łącza do szczegółów — dotknięcie pola nie otwiera wpisu.
struct RecordLink: View {
    @EnvironmentObject private var store: Store
    let entry: Record
    @Environment(\.colorScheme) private var colorScheme
    @State private var share: SharedContent?
    @State private var confirmDelete = false
    var body: some View {
        row
            // Przesunięcie w lewo — usuń, w prawo — udostępnij.
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { confirmDelete = true } label: { Label("Usuń", systemImage: "trash") }
                    .accessibilityIdentifier("swipe-delete-" + entry.title)
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button { share = SharedContent(items: [NoteSharing.text(entry)] + entry.photoIDs.map { store.photoURL($0) as Any }) } label: { Label("Udostępnij", systemImage: "square.and.arrow.up") }
                    .tint(.blue).accessibilityIdentifier("swipe-share-" + entry.title)
            }
            .confirmationDialog("Usunąć „\(entry.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Usuń", role: .destructive) { store.delete(entry) }
                Button("Anuluj", role: .cancel) {}
            } message: { Text("Wpis zniknie też na komputerze po synchronizacji.") }
            .sheet(item: $share) { ShareSheet(items: $0.items) }
    }
    private var row: some View {
        HStack(spacing: 4) {
            if entry.isAction {
                Button { store.toggle(entry) } label: {
                    Image(systemName: entry.done ? "checkmark.square.fill" : "square").font(.system(size: 26))
                        .foregroundStyle(entry.done ? (colorScheme == .dark ? Color(red: 0.51, green: 0.84, blue: 0.70) : Color(red: 0.09, green: 0.39, blue: 0.27)) : entry.workspace.readableAccent)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.borderless)
                    .accessibilityLabel(entry.done ? "Oznacz jako niewykonane" : "Oznacz jako wykonane")
                    .accessibilityIdentifier("row-done-" + entry.title)
            }
            NavigationLink { DetailView(id: entry.id) } label: { RecordRow(entry: entry) }
        }
    }
}
struct RecordRow: View {
    @EnvironmentObject private var store: Store
    let entry: Record
    @Environment(\.colorScheme) private var colorScheme
    private var completedColor: Color { colorScheme == .dark ? Color(red: 0.51, green: 0.84, blue: 0.70) : Color(red: 0.09, green: 0.39, blue: 0.27) }
    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: entry.displayIcon).font(BrandFont.title3).foregroundStyle(entry.isCompleted ? completedColor : entry.statusColor).frame(width: 38, height: 38).background((entry.isCompleted ? completedColor : entry.workspace.readableAccent).opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text((store.taskNumber(entry.id).map { "\($0). " } ?? "") + entry.title).font(BrandFont.headline).foregroundStyle(entry.isCompleted ? completedColor : Color.primary)
                if entry.kind == .task {
                    // Zadanie: w wierszu tylko nazwa, status i pole wykonania. Termin, notatki i checklista są w szczegółach.
                    StatusLabel(entry: entry)
                } else {
                Text(entry.isHomeTask || entry.siteID == nil ? entry.kind.rawValue : store.name(entry.siteID)).font(BrandFont.subheadline).foregroundStyle(.secondary)
                if entry.isAction { StatusLabel(entry: entry) }
                if entry.hasDate { Text(entry.date, format: .dateTime.day().month().year()).font(BrandFont.caption).foregroundStyle(entry.date < Date() && !entry.done ? Color.red : Color.secondary) }
                if entry.kind == .task && !entry.checkpoints.isEmpty { Label("Podzadania: \(entry.checkpoints.filter(\.done).count)/\(entry.checkpoints.count)", systemImage: "checklist").font(BrandFont.caption).foregroundStyle(.secondary) }
                if entry.isAction && entry.workspace == .home && !entry.isHomeTask { Label(entry.service ? "Wymaga serwisanta" : "Mogę wykonać sam", systemImage: entry.service ? "wrench" : "person").font(BrandFont.caption).foregroundStyle(.secondary) }
                }
            }
            Spacer()
            if entry.kind != .task {
                if !entry.important.isEmpty { Image(systemName: "pin.fill").foregroundStyle(.orange) }
                if entry.reminderEnabled && !entry.done { Image(systemName: "bell.fill").foregroundStyle(entry.workspace.readableAccent) }
                if entry.isCompleted && !entry.isAction { Image(systemName: "checkmark.circle.fill").foregroundStyle(completedColor).accessibilityLabel("Wykonane") }
            }
        }.padding(.vertical, 6)
    }
}
struct DashboardView: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace
    @State private var editing: Record?
    var entries: [Record] { store.list(workspace).filter { $0.kind != .device && (workspace == .work || $0.kind == .task) } }
    var tasks: [Record] { entries.filter { $0.isAction && !$0.done } }
    private var upcomingCount: Int { let limit = Date().addingTimeInterval(7 * 86400); return tasks.filter { $0.hasDate && $0.date <= limit }.count }
    private var overdueCount: Int { let today = Calendar.current.startOfDay(for: Date()); return tasks.filter { $0.hasDate && $0.date < today }.count }
    private var donePercent: Int { let all = entries.filter(\.isAction); return all.isEmpty ? 0 : Int((Double(all.filter(\.done).count) / Double(all.count) * 100).rounded()) }
    var body: some View {
        List {
            Section {
                DashboardPanels(workspace: workspace)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0)).listRowBackground(Color.clear)
                WeekStrip(workspace: workspace, dates: tasks.filter(\.hasDate).map(\.date))
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0)).listRowBackground(Color.clear)
            }
            Section("Szybkie dodawanie") {
                ForEach(workspace == .home ? [RecordKind.task] : [.task, .site, .folder]) { kind in
                    Button { var e = Record(); e.workspace = workspace; e.kind = kind; editing = e } label: { Label(kind == .task ? "Dodaj zadanie" : kind == .site ? "Dodaj obiekt" : "Dodaj folder", systemImage: kind.icon).font(BrandFont.headline).foregroundStyle(.black).padding(.vertical, 6) }.listRowBackground(workspace.color)
                }
            }
            // Każdy skrót w osobnym wierszu listy — kilka NavigationLink w jednym wierszu otwierało zły ekran.
            Section("Na skróty") {
                NavigationLink { GlobalSearchView() } label: { Label("Szukaj wszędzie", systemImage: "magnifyingglass").font(BrandFont.headline).frame(minHeight: 44) }.accessibilityIdentifier("open-search")
                NavigationLink { RecordListView(workspace: workspace, kind: .task) } label: { Label("Zadania", systemImage: "checklist").font(BrandFont.headline).frame(minHeight: 44) }.accessibilityIdentifier("open-tasks")
                if workspace == .work {
                    NavigationLink { RecordListView(workspace: workspace, kind: .site) } label: { Label("Obiekty", systemImage: "building.2").font(BrandFont.headline).frame(minHeight: 44) }.accessibilityIdentifier("open-sites")
                    NavigationLink { RecordListView(workspace: workspace, kind: .device) } label: { Label("Urządzenia i adresacja IP", systemImage: "cpu").font(BrandFont.headline).frame(minHeight: 44) }.accessibilityIdentifier("open-devices")
                    NavigationLink { ManualsView() } label: { Label("Manuals", systemImage: "books.vertical").font(BrandFont.headline).frame(minHeight: 44) }.accessibilityIdentifier("open-manuals")
                    NavigationLink { SitesMapView(focus: nil) } label: { Label("Mapa obiektów", systemImage: "map").font(BrandFont.headline).frame(minHeight: 44) }.accessibilityIdentifier("open-map")
                }
                NavigationLink { PlannerCalendarView(workspace: workspace) } label: { Label("Kalendarz", systemImage: "calendar").font(BrandFont.headline).frame(minHeight: 44) }
                if workspace == .home {
                    NavigationLink { MealPlanView() } label: { Label("Jadłospis", systemImage: "fork.knife").font(BrandFont.headline).frame(minHeight: 44) }.accessibilityIdentifier("open-meals")
                    NavigationLink { ShoppingListView() } label: { Label("Lista zakupów", systemImage: "cart").font(BrandFont.headline).frame(minHeight: 44) }.accessibilityIdentifier("open-shopping")
                }
                NavigationLink { if workspace == .home { HomeTaskHistoryView() } else { HistoryOfWorkView(workspace: workspace) } } label: { Label("Historia zadań", systemImage: "clock.arrow.circlepath").font(BrandFont.headline).frame(minHeight: 44) }.accessibilityIdentifier("open-history")
                NavigationLink { AnalysisView(workspace: workspace) } label: { Label("Analiza i statystyki", systemImage: "chart.bar").font(BrandFont.headline).frame(minHeight: 44) }
                NavigationLink { SettingsView() } label: { Label("Ustawienia", systemImage: "gearshape").font(BrandFont.headline).frame(minHeight: 44) }
            }
            Section("Dziś — najważniejsze") {
                if tasks.isEmpty { EmptyViewCard(title: "Brak zadań", text: "Dodaj pierwsze zadanie.") }
                ForEach(tasks.sorted { ($0.hasDate ? $0.date : .distantFuture) < ($1.hasDate ? $1.date : .distantFuture) }.prefix(8)) { entry in
                    RecordLink(entry: entry)
                }
            }
            if workspace == .work { Section("Dokumentacja") {
                NavigationLink { RecordListView(workspace: workspace, kind: .note) } label: { Label("Notatki", systemImage: "note.text") }
                NavigationLink { RecordListView(workspace: workspace, kind: .estimate) } label: { Label("Wyceny i kosztorysy", systemImage: "plus.forwardslash.minus") }
                NavigationLink { FolderListView(workspace: workspace) } label: { Label("Foldery robót", systemImage: "folder") }
            }
            }
            if workspace == .work { Section("Ewidencja") { NavigationLink { WorkHoursView() } label: { Label("Godziny pracy", systemImage: "clock") } } }
            Section("Najbliższe terminy") {
                let upcoming = entries.filter { !$0.done && ($0.hasDate || $0.reminderEnabled) }.sorted { ($0.reminderEnabled ? $0.reminderDate : $0.date) < ($1.reminderEnabled ? $1.reminderDate : $1.date) }
                if upcoming.isEmpty { Text("Brak zaplanowanych terminów").foregroundStyle(.secondary) }
                ForEach(upcoming.prefix(4)) { entry in RecordLink(entry: entry) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(EVBackground(workspace: workspace))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { EditorView(initial: $0) }
    }
}
struct WidgetListTarget: Identifiable { let workspace: Workspace; var id: String { workspace.rawValue } }
struct StatView: View {
    let value: Int; let title: String; let color: Color
    var body: some View { VStack(alignment: .leading, spacing: 8) { Text("\(value)").font(BrandFont.largeTitle.bold()).foregroundStyle(color); Text(title).font(BrandFont.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading) }
}
struct EmptyViewCard: View {
    let title: String; let text: String
    var body: some View { VStack(alignment: .leading, spacing: 8) { Text(title).font(BrandFont.headline); Text(text).font(BrandFont.subheadline).foregroundStyle(.secondary) }.padding(.vertical, 14) }
}
struct InstallationsView: View {
    let workspace: Workspace
    var body: some View {
        List {
            // Zadania na samej górze; usterki i przeglądy są zadaniami, wykonane trafiają do Historii zadań.
            Section {
                NavigationLink { RecordListView(workspace: workspace, kind: .task) } label: { Label("Zadania", systemImage: "checklist").font(BrandFont.headline).padding(.vertical, 10) }.accessibilityIdentifier("praca-tasks")
                NavigationLink { HistoryOfWorkView(workspace: workspace) } label: { Label("Historia zadań", systemImage: "clock.arrow.circlepath").padding(.vertical, 6) }
            }
            Section("Obiekty i urządzenia") {
                NavigationLink { RecordListView(workspace: workspace, kind: .site) } label: { Label("Obiekty", systemImage: RecordKind.site.icon).padding(.vertical, 6) }
                NavigationLink { RecordListView(workspace: workspace, kind: .device) } label: { Label("Urządzenia", systemImage: RecordKind.device.icon).padding(.vertical, 6) }
                NavigationLink { IPPlansView() } label: { Label("Adresacja IP", systemImage: "network").padding(.vertical, 6) }
            }
            Section("Dokumentacja") {
                NavigationLink { RecordListView(workspace: workspace, kind: .note) } label: { Label("Notatki", systemImage: RecordKind.note.icon).padding(.vertical, 6) }
                NavigationLink { RecordListView(workspace: workspace, kind: .estimate) } label: { Label("Wyceny", systemImage: RecordKind.estimate.icon).padding(.vertical, 6) }
                NavigationLink { FolderListView(workspace: workspace) } label: { Label("Foldery robót", systemImage: "folder").padding(.vertical, 6) }
            }
            Section("Więcej") {
                NavigationLink { AnalysisView(workspace: workspace) } label: { Label("Analiza i statystyki", systemImage: "chart.bar") }
                if workspace == .work { NavigationLink { WorkHoursView() } label: { Label("Godziny pracy", systemImage: "clock") } }
            }
        }.navigationTitle("Praca")
    }
}
struct RecordListView: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace; let kind: RecordKind
    @State private var query = ""
    @State private var editing: Record?
    @State private var scanning = false
    @State private var found: ScannedDevice?
    struct ScannedDevice: Identifiable, Hashable { let id: UUID }
    var rows: [Record] { (kind == .task ? store.list(workspace).filter { $0.isAction && !$0.done } : store.list(workspace, kind)).filter { query.isEmpty || ($0.title + " " + $0.notes + " " + $0.important + " " + $0.model + " " + $0.serial + " " + store.name($0.siteID)).localizedCaseInsensitiveContains(query) } }
    var body: some View {
        VStack(spacing: 0) { recordsList }
            .scrollContentBackground(.hidden).background(EVBackground(workspace: workspace))
            .navigationTitle(kind == .device ? "Urządzenia" : kind == .estimate ? "Wyceny" : kind.rawValue).searchable(text: $query, prompt: "Szukaj wpisu")
            .toolbar {
                if kind == .device {
                    ToolbarItem(placement: .primaryAction) {
                        Button { scanning = true } label: { Label("Skanuj kod", systemImage: "qrcode.viewfinder") }.accessibilityIdentifier("device-scan")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: createEntry) { Label(kind == .estimate ? "Dodaj kosztorys" : "Dodaj wpis", systemImage: "plus") }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("record-create-toolbar")
                }
            }
            .sheet(item: $editing) { EditorView(initial: $0) }
            .sheet(isPresented: $scanning) { CodeScannerSheet(title: "Skanuj urządzenie") { code in openScanned(code) } }
            .navigationDestination(item: $found) { DetailView(id: $0.id) }
    }
    /// Znany numer seryjny → karta urządzenia z historią serwisu; nowy → formularz urządzenia z wpisanym numerem.
    private func openScanned(_ code: String) {
        if let device = CodeScan.findDevice(store.records, code: code) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { found = ScannedDevice(id: device.id) }; return }
        let parsed = CodeScan.parse(code)
        var entry = Record(); entry.kind = .device; entry.workspace = workspace; entry.serial = parsed.serial; entry.model = parsed.model ?? ""
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { editing = entry }
    }
    private var recordsList: some View {
        List {
            if kind == .device && workspace == .work {
                Section {
                    NavigationLink { IPPlansView() } label: { Label("Adresacja IP obiektów", systemImage: "network").font(BrandFont.headline) }
                        .accessibilityIdentifier("open-ipplans")
                } footer: { Text("Plany adresów należą do obiektów. Z planu dodasz urządzenia do rejestru, a karta urządzenia pokaże jego adres IP.") }
            }
            if kind == .estimate {
                Button(action: createEntry) { Label("Dodaj kosztorys", systemImage: "plus.circle.fill").font(BrandFont.headline) }
                    .buttonStyle(.borderedProminent).tint(workspace.color).foregroundStyle(.black)
                    .accessibilityIdentifier("record-create-inline")
            }
            if rows.isEmpty { EmptyViewCard(title: kind == .estimate ? "Brak kosztorysów" : "Brak wpisów", text: kind == .estimate ? "Wybierz Dodaj kosztorys, wpisz tytuł i dodaj pozycje." : "Naciśnij +, aby dodać pierwszy wpis.") }
            ForEach(rows) { entry in RecordLink(entry: entry) }
        }
    }
    private func createEntry() {
        var entry = Record(); entry.kind = kind; entry.workspace = workspace; entry.done = kind == .work
        editing = entry
    }
}
struct FolderListView: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace
    @State private var editing: Record?
    var body: some View {
        List {
            let folders = store.list(workspace, .folder)
            if folders.isEmpty { EmptyViewCard(title: "Twój pierwszy folder robót", text: "Utwórz folder dla budowy lub zlecenia. Dodawaj prace, zdjęcia, notatki i ważne ustalenia.") }
            ForEach(folders) { folder in NavigationLink { DetailView(id: folder.id) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Label(folder.title, systemImage: "folder.fill").font(BrandFont.headline)
                    let members = store.records.filter { $0.folderID == folder.id && [.work, .note, .estimate].contains($0.kind) }
                    Text("\(members.filter { $0.kind == .work }.count) prac · \(members.filter { $0.kind == .note }.count) notatek · \(folder.photoIDs.count + members.reduce(0) { $0 + $1.photoIDs.count }) zdjęć").font(BrandFont.caption).foregroundStyle(.secondary)
                    if !folder.important.isEmpty { Label("Ważne ustalenia", systemImage: "pin.fill").font(BrandFont.caption).foregroundStyle(.orange) }
                }.padding(.vertical, 12)
            } }
            let loose = store.list(workspace, .work).filter { $0.folderID == nil }
            if !loose.isEmpty { Section("Prace bez folderu") { ForEach(loose) { entry in RecordLink(entry: entry) } } }
        }.navigationTitle("Foldery robót")
            .toolbar { Button { var e = Record(); e.kind = .folder; e.workspace = workspace; editing = e } label: { Image(systemName: "folder.badge.plus") }.accessibilityLabel("Nowy folder") }
            .sheet(item: $editing) { EditorView(initial: $0) }
    }
}
struct DatesView: View {
    @EnvironmentObject private var store: Store
    let workspace: Workspace
    var events: [Record] { store.list(workspace).filter { !$0.done && ($0.hasDate || $0.reminderEnabled) }.sorted { ($0.reminderEnabled ? $0.reminderDate : $0.date) < ($1.reminderEnabled ? $1.reminderDate : $1.date) } }
    var body: some View {
        List {
            Section {
                Text("Przypomnienia ustalasz przy dodawaniu lub edycji wpisu. iOS może wyświetlić je również po zamknięciu aplikacji.").font(BrandFont.subheadline)
                Button("Włącz powiadomienia iPhone’a") { Task { await store.requestNotifications() } }
            }
            if events.isEmpty { EmptyViewCard(title: "Brak terminów", text: "Dodaj datę lub alarm do zadania, przeglądu albo notatki.") }
            ForEach(events) { entry in NavigationLink { DetailView(id: entry.id) } label: { VStack(alignment: .leading, spacing: 7) {
                RecordRow(entry: entry)
                if entry.reminderEnabled { Label(entry.reminderDate.formatted(date: .abbreviated, time: .shortened), systemImage: "bell").font(BrandFont.subheadline).foregroundStyle(entry.workspace.readableAccent) }
            } } }
            Section { Text("Kolejka obejmuje 60 najbliższych przyszłych alarmów i aktualizuje się po otwarciu aplikacji lub zapisie. Tryb skupienia i ustawienia iOS mogą wyciszyć alerty.").font(BrandFont.footnote).foregroundStyle(.secondary) }
        }.navigationTitle("Terminy i alarmy")
    }
}
