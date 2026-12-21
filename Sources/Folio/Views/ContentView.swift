import AppKit
import SwiftUI
import FolioCore

struct ContentView: View {
    @StateObject private var model = BrowserModel()
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var fileAreaFocused: Bool
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 260)
        } detail: {
            VStack(spacing: 0) {
                BreadcrumbBar()
                    .sheet(item: $model.infoItem) { item in
                        InfoSheet(item: item)
                            .environmentObject(model)
                    }
                FileAreaView(fileAreaFocused: $fileAreaFocused)
                StatusBarView()
            }
            .frame(minWidth: 640, minHeight: 420)
            .background(
                ZStack {
                    Color(nsColor: .controlBackgroundColor)
                    // Deeper, neutral charcoal shading (no accent tint) so glass surfaces stand out.
                    LinearGradient(
                        colors: [
                            Color.black.opacity(colorScheme == .dark ? 0.26 : 0.035),
                            Color.black.opacity(colorScheme == .dark ? 0.08 : 0.0),
                            Color.black.opacity(colorScheme == .dark ? 0.20 : 0.025),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .ignoresSafeArea()
            )
            .navigationTitle(model.windowTitle)
            .navigationSubtitle(model.isSearchActive ? "Search results" : "")
            .toolbar { toolbarContent }
            .sheet(isPresented: $model.isShowingGoToFolder) {
                GoToFolderSheet()
                    .environmentObject(model)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $model.isShowingPermissionPopup) {
            PermissionSheet()
                .environmentObject(model)
        }
        .sheet(item: $model.conflictRequest) { request in
            ConflictSheet(request: request)
                .environmentObject(model)
        }
        .alert("Operation Failed", isPresented: errorAlertBinding) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.appDidBecomeActive()
        }
        .onChange(of: model.searchFocusRequest) { _, _ in
            searchFocused = true
        }
        .onChange(of: searchFocused) { _, focused in
            model.isSearchFieldFocused = focused
            if !focused {
                DispatchQueue.main.async { fileAreaFocused = true }
            }
        }
        .onAppear {
            DispatchQueue.main.async { fileAreaFocused = true }
            model.promptForPermissionsIfNeeded()
        }
        .background(WindowAccessor().frame(width: 0, height: 0))
        .overlay {
            if let progress = model.operationProgress {
                OperationProgressOverlay(progress: progress) {
                    model.cancelCurrentOperation()
                }
            }
        }
        .environmentObject(model)
        .focusedSceneObject(model)
    }

    private var errorAlertBinding: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { newValue in
                if !newValue { model.errorMessage = nil }
            }
        )
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button {
                model.goBack()
            } label: {
                Image(systemName: "chevron.left")
            }
            .help("Back (⌘[)")
            .disabled(!model.canGoBack)

            Button {
                model.goForward()
            } label: {
                Image(systemName: "chevron.right")
            }
            .help("Forward (⌘])")
            .disabled(!model.canGoForward)

            Button {
                model.goToEnclosingFolder()
            } label: {
                Image(systemName: "chevron.up")
            }
            .help("Enclosing Folder (⌘↑)")

            Button {
                model.toggleGoPanel()
            } label: {
                Image(systemName: "location")
            }
            .help("Go: recent folders, locations and Go to Folder… (⇧⌘G)")
            .popover(isPresented: $model.isShowingGoPanel, arrowEdge: .bottom) {
                GoPanelView()
                    .environmentObject(model)
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Picker("View", selection: $model.viewMode) {
                ForEach(ViewMode.allCases) { mode in
                    Image(systemName: mode.symbol)
                        .accessibilityLabel(mode.title)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.trailing, 4)
            .help("View mode (⌘1 / ⌘2 / ⌘3)")

            Menu {
                ForEach(SortField.allCases, id: \.self) { field in
                    Button {
                        model.toggleSort(field)
                    } label: {
                        if model.sortField == field {
                            Label(
                                "\(field.title) (\(model.sortAscending ? "Ascending" : "Descending"))",
                                systemImage: model.sortAscending ? "chevron.up" : "chevron.down"
                            )
                        } else {
                            Text(field.title)
                        }
                    }
                }
                Divider()
                Toggle("Keep Folders on Top", isOn: $model.foldersOnTop)
                Toggle("Show Hidden Files", isOn: $model.showHidden)
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .help("Sort")
            .disabled(model.isRecentsActive)

            Button {
                model.newFolder()
            } label: {
                Image(systemName: "folder.badge.plus")
            }
            .help("New Folder (⇧⌘N)")
            .disabled(model.isSearchActive)
            .padding(.trailing, 8)

            SearchFieldView(searchFocused: $searchFocused)
        }
    }
}
