import SwiftUI
import UniformTypeIdentifiers
import UIKit

enum AppDestination: Equatable {
    case home
    case map
    case settings
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase

    let viewModel: MainViewModel

    @State private var destination: AppDestination = .home
    @State private var previousDestination: AppDestination = .home

    // File exporter / importer states
    @State private var showJsonExporter = false
    @State private var exportDocument = DailyTraceJsonDocument()
    @State private var exportFilename = BackupManager.defaultBackupFilename()

    @State private var showJsonImporter = false
    @State private var pendingImportReplace = false

    var body: some View {
        let palette = viewModel.palette

        ZStack {
            Group {
                switch destination {
                case .home:
                    HomeScreen(
                        viewModel: viewModel,
                        onOpenMap: {
                            withAnimation(.easeInOut(duration: 0.24)) {
                                destination = .map
                            }
                        },
                        onOpenSettings: {
                            previousDestination = .home
                            withAnimation(.easeInOut(duration: 0.24)) {
                                destination = .settings
                            }
                        },
                        onRequestPermissions: {
                            viewModel.trackingService.requestLocationWhenInUsePermission()
                        }
                    )
                    .transition(.opacity)

                case .map:
                    MapScreen(
                        viewModel: viewModel,
                        onBack: {
                            withAnimation(.easeInOut(duration: 0.24)) {
                                destination = .home
                            }
                        },
                        onOpenSettings: {
                            previousDestination = .map
                            withAnimation(.easeInOut(duration: 0.24)) {
                                destination = .settings
                            }
                        }
                    )
                    .transition(.opacity)

                case .settings:
                    SettingsScreen(
                        viewModel: viewModel,
                        onBack: {
                            withAnimation(.easeInOut(duration: 0.24)) {
                                destination = previousDestination
                            }
                        },
                        onExportLocalJson: {
                            prepareLocalJsonExport()
                        },
                        onImportLocalJson: { replace in
                            pendingImportReplace = replace
                            showJsonImporter = true
                        },
                        onRestoreFromGoogleDrive: { replace in
                            pendingImportReplace = replace
                            showJsonImporter = true
                        }
                    )
                    .transition(.move(edge: .trailing))
                }
            }

            // Floating Toast Overlay
            if let message = viewModel.toastMessage {
                VStack {
                    Spacer()
                    Text(message)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(
                            Capsule()
                                .fill(Color(argb: 0xFF16181D).opacity(0.92))
                        )
                        .shadow(color: Color.black.opacity(0.25), radius: 10, x: 0, y: 4)
                        .padding(.bottom, 42)
                }
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
                .animation(.easeInOut(duration: 0.22), value: viewModel.toastMessage)
                .zIndex(100)
            }
        }
        .environment(\.appPalette, palette)
        .preferredColorScheme(palette.isDark ? .dark : .light)
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                viewModel.refreshOnAppForeground()
            case .background:
                viewModel.handleAppDidEnterBackground()
            default:
                break
            }
        }
        .fileExporter(
            isPresented: $showJsonExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: exportFilename
        ) { result in
            viewModel.handleLocalExportResult(result)
        }
        .fileImporter(
            isPresented: $showJsonImporter,
            allowedContentTypes: [.json, .item],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    viewModel.importLocalBackup(from: url, replaceExisting: pendingImportReplace)
                }
            case .failure:
                viewModel.emitToast("导入备份失败：文件格式无效")
            }
        }
        .sheet(item: Binding(
            get: { viewModel.pendingShareFile },
            set: { viewModel.pendingShareFile = $0 }
        )) { prepared in
            ShareSheetView(activityItems: [prepared.fileURL])
                .ignoresSafeArea()
        }
    }

    private func prepareLocalJsonExport() {
        switch viewModel.makeBackupJsonData() {
        case .success(let data):
            exportDocument = DailyTraceJsonDocument(data: data)
            exportFilename = BackupManager.defaultBackupFilename()
            showJsonExporter = true
        case .failure(let error):
            viewModel.emitToast("导出备份失败：\(error.localizedDescription)")
        }
    }
}

struct ShareSheetView: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
