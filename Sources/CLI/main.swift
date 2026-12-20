import Foundation

// Use Argument Parser's command tree with our single diagnostic and exit-code policy.
/// Runs the selected command, cancels pending work on termination signals, and returns a shell exit status.
func startCLI() async -> Int32 {
    if #unavailable(macOS 27) {
        FileHandle.standardError.write(Data("spook requires macOS 27 or later on Apple Silicon.\n".utf8))
        return 1
    }
    if CommandLine.arguments.dropFirst().first == GuestScript.writerFlag {
        do {
            try GuestScript.writeAsAdministrator(Array(CommandLine.arguments.dropFirst(2)))
            return 0
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            return 1
        }
    }
    if ProcessInfo.processInfo.environment["SPOOK_SSH_ASKPASS"] == "1" {
        do { try GuestShell.answerPasswordRequest(); return 0 }
        catch { return 1 }
    }
    var cli = CLI()
    cli.diagnostics = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
    do {
        try cli.run(Array(CommandLine.arguments.dropFirst()))
        if let work = cli.pending {
            let task = Task { try await work() }
            let sources = [SIGINT, SIGTERM, SIGHUP].map { number -> DispatchSourceSignal in
                signal(number, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
                source.setEventHandler { task.cancel() }
                source.resume()
                return source
            }
            defer {
                for source in sources { source.cancel() }
                for number in [SIGINT, SIGTERM, SIGHUP] { signal(number, SIG_DFL) }
            }
            try await task.value
            if task.isCancelled { return 130 }
        }
        return 0
    } catch is CancellationError { return 130 }
    catch {
        FileHandle.standardError.write(Data(cli.colors.diagnostic(error).utf8))
        return (error as? Failure)?.code ?? 1
    }
}

exit(await startCLI())
