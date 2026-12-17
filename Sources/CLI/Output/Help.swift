import ArgumentParser
import Foundation

/// Dynamic completions for VM names, library entries, and saved profiles.
extension CompletionKind {
    /// Offers machine names from a short inventory request.
    static var machines: Self { .custom { _, _, _ in candidates(.ps) } }
    /// Offers reusable templates from the service catalog.
    static var templates: Self { .custom { _, _, _ in candidates(.templateList) } }
    /// Offers locally configured profile names.
    static var profiles: Self { .custom { _, _, _ in (try? Settings().profileNames()) ?? [] } }
    /// Offers cached restore image names.
    static var images: Self { .custom { _, _, _ in candidates(.images) } }
    /// Offers snapshot labels for the preceding VM name.
    static var snapshots: Self {
        .custom { words, position, _ in
            guard let name = words.prefix(position).last(where: { validIdentifier($0) }) else { return [] }
            return candidates(.snapshotList, name)
        }
    }

    // Shell completion should be quick and silent even when the daemon is offline.
    private static func candidates(_ command: Request.Command, _ name: String = "") -> [String] {
        guard let r = try? sendRequest(Request(command: command, name: name), image: nil, timeout: .now() + 1)
        else { return [] }
        if command == .ps { return r.machines.map(\.machine.name) }
        if let files = r.files { return files.map(\.name) }
        return r.message.split(separator: "\n").compactMap { $0.split(separator: "\t").first.map(String.init) }
    }
}

extension CLI {
    // Common options can occur before or after a subcommand. Never parse remote argv.
    /// Resolves global flags and contextual help while preserving arguments after the remote command separator.
    ///
    /// - Returns: The parsed command, or nil if this invocation only needed help or version output.
    /// - Throws: A usage error for an unknown command, invalid arguments, or unsupported preview.
    mutating func parse(_ arguments: [String]) throws -> (any ParsableCommand)? {
        var args = arguments
        pending = nil
        colors.mode = .auto
        if args.isEmpty || args == ["help"] || args == ["-h"] || args == ["--help"] {
            showHelp()
            return nil
        }
        let helpVerb = args.first == "help"
        if helpVerb {
            args.removeFirst()
            args.append("--help")
        }

        var globals: [String] = []
        var local: [String] = []
        var index = 0
        var hasColor = false
        while index < args.count {
            let value = args[index]
            if value == "--" || value == "---completion" {
                local += args[index...]
                break
            }
            if value == "--shell", index + 1 < args.count {
                local += [value, args[index + 1]]
                index += 2
                continue
            }
            if ["--disk", "--memory", "--size", "--cpus"].contains(value), index + 1 < args.count,
               args[index + 1].wholeMatch(of: #/-[0-9]+[gG]?/#) != nil {
                throw Failure("\(value) requires a positive value.", code: 2)
            }
            if value == "--color" || value.hasPrefix("--color=") {
                guard !hasColor else { throw Failure("Specify --color only once.", code: 2) }
                hasColor = true
                globals.append(value)
                if value == "--color", index + 1 < args.count {
                    index += 1
                    globals.append(args[index])
                }
            } else if ["--verbose","-v","--quiet","-q","--no-input","--json","--dry-run"].contains(value) {
                globals.append(value)
            } else { local.append(value) }
            index += 1
        }
        do {
            let options = try CommonOptions.parse(globals)
            quiet = options.quiet
            verbose = options.verbose
            noInput = options.noInput || options.json || colors.environment["CI"] == "true"
            dryRun = options.dryRun
            asJSON = options.json
            colors.mode = asJSON ? .never : options.color
            if quiet && verbose { throw Failure("Choose either --quiet or --verbose.", code: 2) }
            if local.isEmpty { showHelp(); return nil }
            if local.count > 1, local[0] == "run", local[1].hasPrefix("oci://") { local.insert("environment", at: 0) }
            let front = local.prefix { $0 != "--" }
            if front.first == "version" || front.first == "--version" {
                guard local.count == 1 else { throw Failure("Use spook --version.", code: 2) }
                local = ["--version"]
            }
            if !local[0].hasPrefix("-") {
                var command: ParsableCommand.Type = Spook.self
                for word in front.prefix(while: { !$0.hasPrefix("-") }) {
                    let children = command.configuration.subcommands
                    if children.isEmpty {
                        if helpVerb { throw Failure("Unexpected help topic '\(word)'.", code: 2) }
                        break
                    }
                    guard let match = children.first(where: { $0.configuration.commandName == word }) else {
                        let choices = children.compactMap { $0.configuration.commandName }
                        let guess = choices.min { distance($0,word) < distance($1,word) }
                        let hint = guess.flatMap { distance($0,word) <= 2 ? " Did you mean '\($0)'?" : nil } ?? ""
                        throw Failure("Unknown command '\(word)'.\(hint) See spook --help.", code: 2)
                    }
                    command = match
                }
                if front.contains("--help") || front.contains("-h") {
                    let help = Spook.helpMessage(for: command, columns: max(50, terminalSize().width))
                    output(help + "\nGLOBAL OPTIONS:\n  --json  --quiet  --verbose  --no-input  --dry-run  --color <mode>")
                    return nil
                }
            } else if ["-h","--help"].contains(local[0]) { showHelp(); return nil }
            if local == ["--version"] { output("spook \(spookVersion) · Spooky Labs"); return nil }
            let action = try Spook.parseAsRoot(local)
            if dryRun && !["storage","environment","volume","create","rm","template","snapshot","image","system","config","stop","restart","cp"].contains(local[0]) {
                throw Failure("This command does not support --dry-run.", code: 2)
            }
            return action
        } catch let error as Failure { throw error }
        catch {
            let text = Spook.fullMessage(for: error)
            if Spook.exitCode(for: error).rawValue == 0 {
                output(text)
                return nil
            }
            throw Failure(text, code: 2)
        }
    }

    /// Writes the top-level command overview sized for the terminal.
    func showHelp() {
        let title = "spook \(spookVersion) · Spooky Labs"
        let usage = Spook.helpMessage().replacingOccurrences(of: "USAGE:", with: "Usage\n ")
        output(title + "\n\n" + usage)
    }
}

private func distance(_ candidate: String, _ word: String) -> Int {
    guard word.utf8.count < 64 else { return Int.max }
    var row = Array(0...candidate.count)
    for (i, char) in word.enumerated() {
        var next = [i + 1]
        for (j, other) in candidate.enumerated() {
            next.append(min(row[j+1]+1, next[j]+1, row[j] + (char == other ? 0 : 1)))
        }
        row = next
    }
    return row.last ?? Int.max
}
