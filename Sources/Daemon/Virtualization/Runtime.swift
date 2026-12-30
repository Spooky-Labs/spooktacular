import Foundation
import Virtualization

/// The VM copies its configuration at initialization. Keep the validation result
/// from that exact configuration without opening the disks or network again.
@MainActor
struct PreparedGuest {
    let runtime: any GuestRuntime
    let saveSupport: Result<Void, Error>

    init(_ runtime: any GuestRuntime, validateSave: () throws -> Void) {
        self.runtime = runtime
        self.saveSupport = Result(catching: validateSave)
    }
}

/// The main-actor operations the daemon requires from a real or simulated VM.
@MainActor
protocol GuestRuntime: AnyObject {
    /// The current Virtualization lifecycle state.
    var state: VZVirtualMachine.State { get }
    /// Whether the VM can pause execution now.
    var canPause: Bool { get }
    /// Whether the VM can resume execution now.
    var canResume: Bool { get }
    /// Whether the guest can receive a cooperative shutdown request now.
    var canRequestStop: Bool { get }
    /// Whether an immediate power-off is currently possible.
    var canStop: Bool { get }
    /// Starts the VM with a delegate for shutdown notifications and optional first-boot setup.
    func boot(delegate: VZVirtualMachineDelegate, setup: VZMacGuestProvisioningOptions?) async throws
    /// Installs macOS from a local restore image.
    func install(from image: URL) async throws
    func saveMachineStateTo(url: URL) async throws
    func restore(from url: URL, delegate: VZVirtualMachineDelegate) async throws
    /// Suspends guest execution while retaining memory.
    func pause() async throws
    /// Continues execution from a paused state.
    func resume() async throws
    /// Cuts virtual power without waiting for the guest to save changes.
    ///
    /// > Warning: Use only after an explicit force request.
    func stop() async throws
    /// Asks the guest to shut down and returns before shutdown completes.
    ///
    /// A guest can ignore the request or wait for confirmation. Use the delegate to determine the outcome.
    func requestStop() throws
}

/// Adapts Apple's virtual machine to the daemon's runtime interface.
extension VZVirtualMachine: GuestRuntime {
    /// Attaches the delegate before starting the VM, applying provisioning options only when supplied.
    func boot(delegate: VZVirtualMachineDelegate, setup: VZMacGuestProvisioningOptions?) async throws {
        guard canStart else { throw Failure("The virtual machine cannot start in its current state.") }
        self.delegate = delegate
        if let setup {
            let options = VZMacOSVirtualMachineStartOptions()
            try options.setGuestProvisioning(setup)
            try await start(options: options)
        } else {
            try await start()
        }
    }

    func restore(from url: URL, delegate: VZVirtualMachineDelegate) async throws {
        self.delegate = delegate
        try await restoreMachineStateFrom(url: url)
    }

    /// Runs Apple's macOS installer and reports percentage changes to the current job.
    func install(from image: URL) async throws {
        let installer = VZMacOSInstaller(virtualMachine: self, restoringFromImageAt: image)
        let report = Activity.current
        let observation = installer.progress.observe(\.fractionCompleted, options: [.initial, .new]) { progress, _ in
            report?(JobProgress(stage: "Installing macOS", completed: Int64(progress.fractionCompleted * 100), total: 100))
        }
        defer { observation.invalidate() }
        let progress = installer.progress
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await installer.install()
        } onCancel: {
            // Never stop or pause a VM during installation. Await install() before cleanup.
            progress.cancel()
        }
    }
}
