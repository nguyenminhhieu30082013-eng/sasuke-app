import Foundation
import SwiftUI

/// A patch package shipped inside the app bundle. The file is copied to the
/// app's Resources build phase, not imported into the user's patch library.
struct BuiltInModDefinition: Hashable {
    let resourceName: String
    let title: String
}

private let builtInModDefinitions: [BuiltInModDefinition] = [
    .init(resourceName: "AimCo", title: "Aim Cổ"),
    .init(resourceName: "Aimlock", title: "Aimlock"),
    .init(resourceName: "AimHead", title: "AimHead"),
]

struct BuiltInMod: Identifiable, Hashable {
    let definition: BuiltInModDefinition
    let project: PatchProject

    var id: UUID { project.id }
    var title: String { definition.title }
    var detail: String { project.allBundleIdentifiers.first ?? "com.garena.ffvn" }
}

/// Applies one bundled `.3105` package at a time. All three mods replace the
/// same `assetindexer` file, so turning one on restores the others first.
@MainActor
final class BuiltInModsController: ObservableObject {
    @Published private(set) var mods: [BuiltInMod] = []
    @Published private(set) var activeID: UUID?
    @Published private(set) var isBusy = false

    var activeResourceName: String? {
        guard let activeID, let mod = mods.first(where: { $0.id == activeID }) else { return nil }
        return mod.definition.resourceName
    }

    var modStates: [String: Bool] {
        Dictionary(uniqueKeysWithValues: mods.map {
            ($0.definition.resourceName, $0.id == activeID)
        })
    }

    var loadedResourceNames: Set<String> {
        Set(mods.map { $0.definition.resourceName })
    }
    @Published var alert: PatchStoreAlert?
    @Published private(set) var hasLoaded = false

    func refreshIfNeeded() {
        if hasLoaded {
            refreshActive()
        } else {
            reload()
        }
    }

    func reload() {
        guard !isBusy else { return }
        isBusy = true
        Task.detached(priority: .userInitiated) {
            var loaded: [BuiltInMod] = []
            var missing: [String] = []
            for definition in builtInModDefinitions {
                guard let url = Self.resourceURL(named: definition.resourceName) else {
                    missing.append(definition.title)
                    continue
                }
                do {
                    let data = try Data(contentsOf: url, options: .mappedIfSafe)
                    let package = try PatchPackageCodec.decode(data, password: nil)
                    loaded.append(BuiltInMod(definition: definition, project: package.project))
                } catch {
                    missing.append(definition.title)
                }
            }
            let active = loaded.first {
                DevicePatchService.latestReceipt(projectID: $0.id) != nil
            }?.id
            let missingMessage = missing.isEmpty ? nil : missing.joined(separator: ", ")
            await MainActor.run {
                self.mods = loaded
                self.activeID = active
                self.isBusy = false
                self.hasLoaded = true
                if let missingMessage {
                    self.alert = PatchStoreAlert(
                        titleKey: "common.failed",
                        messageKey: "mods.missing",
                        messageArgument: missingMessage
                    )
                }
            }
        }
    }

    func toggle(resourceName: String) {
        guard !isBusy else { return }
        guard hasLoaded else {
            reload()
            return
        }
        guard let mod = mods.first(where: { $0.definition.resourceName == resourceName }) else {
            alert = PatchStoreAlert(titleKey: "mods.title", messageKey: "mods.unavailable")
            return
        }
        if activeID == mod.id {
            disable(mod)
        } else {
            enable(mod)
        }
    }

    private func enable(_ mod: BuiltInMod) {
        guard !isBusy, activeID != mod.id else { return }
        isBusy = true
        let others = mods.filter { $0.id != mod.id }
        let project = mod.project
        Task.detached(priority: .userInitiated) {
            do {
                for other in others {
                    guard let receipt = DevicePatchService.latestReceipt(projectID: other.id) else {
                        continue
                    }
                    try Self.restore(receipt: receipt)
                }
                do {
                    _ = try DevicePatchService.apply(project: project)
                } catch let error as PatchPackageError {
                    if case .projectAlreadyApplied = error {
                        // The receipt was written by an earlier run.
                    } else {
                        throw error
                    }
                }
                await MainActor.run {
                    self.activeID = mod.id
                    self.isBusy = false
                }
            } catch {
                let alert = Self.alert(for: error, fallbackKey: "patch.error.apply")
                await MainActor.run {
                    self.isBusy = false
                    self.alert = alert
                    self.refreshActive()
                }
            }
        }
    }

    private func disable(_ mod: BuiltInMod) {
        guard !isBusy, activeID == mod.id else { return }
        isBusy = true
        Task.detached(priority: .userInitiated) {
            do {
                guard let receipt = DevicePatchService.latestReceipt(projectID: mod.id) else {
                    await MainActor.run {
                        self.activeID = nil
                        self.isBusy = false
                    }
                    return
                }
                try Self.restore(receipt: receipt)
                await MainActor.run {
                    self.activeID = nil
                    self.isBusy = false
                    self.refreshActive()
                }
            } catch {
                let alert = Self.alert(for: error, fallbackKey: "patch.error.restore")
                await MainActor.run {
                    self.isBusy = false
                    self.alert = alert
                    self.refreshActive()
                }
            }
        }
    }

    private func refreshActive() {
        let loaded = mods
        guard !loaded.isEmpty else { return }
        Task.detached(priority: .utility) {
            let active = loaded.first {
                DevicePatchService.latestReceipt(projectID: $0.id) != nil
            }?.id
            await MainActor.run {
                self.activeID = active
            }
        }
    }

    private nonisolated static func restore(receipt: PatchTransactionReceipt) throws {
        let inspection = try DevicePatchService.inspectRestore(receipt: receipt)
        if !inspection.changedTargets.isEmpty {
            throw PatchPackageError.restoreTargetsChanged(
                inspection.changedTargets.map(\.displayPath)
            )
        }
        try DevicePatchService.restore(receipt: receipt)
    }

    private nonisolated static func alert(for error: Error, fallbackKey: String) -> PatchStoreAlert {
        if let packageError = error as? PatchPackageError {
            return PatchStoreAlert(
                titleKey: "common.failed",
                messageKey: packageError.localizationKey,
                messageArgument: packageError.localizationArgument
            )
        }
        return PatchStoreAlert(titleKey: "common.failed", messageKey: fallbackKey)
    }

    private nonisolated static func resourceURL(named name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "3105")
            ?? Bundle.main.url(forResource: name, withExtension: "3105", subdirectory: "Mods")
            ?? Bundle.main.url(forResource: name, withExtension: "3105", subdirectory: "Resources")
    }
}
