import Foundation

extension CLI {
    func manageStorage(_ command: String, _ args: inout Arguments) throws {
        let verb = try args.next()
        var request: Request
        switch (command, verb) {
        case ("template", "list"): request = Request(command: .templateList)
        case ("template", "create"):
            let label = try args.next()
            guard let vm = try args.option("--from") else { throw Failure("Specify --from NAME.") }
            request = Request(command: .templateCreate, name: vm, source: label)
        case ("template", "rm"): request = Request(command: .templateRemove, name: try args.next())
        case ("snapshot", "list"): request = Request(command: .snapshotList, name: try args.next())
        case ("snapshot", "create"), ("snapshot", "restore"), ("snapshot", "rm"):
            let action: Request.Command = verb == "create" ? .snapshotCreate : verb == "restore" ? .snapshotRestore : .snapshotRemove
            request = Request(command: action, name: try args.next(), source: try args.next())
        default: throw Failure("Unknown \(command) action. See spook --help.")
        }
        if verb == "rm" || verb == "restore" {
            guard args.flag("--yes") else { throw Failure("Confirm destructive operation with --yes.") }
            request.force = true
        }
        try args.end()
        let response = try send(request)
        if verb == "list" { output(response.message) }
        else { message(response.message) }
    }
}
