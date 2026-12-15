import Foundation

do { try CLI().run(Array(CommandLine.arguments.dropFirst())) }
catch {
    FileHandle.standardError.write(Data("spook: \(error.localizedDescription)\n".utf8))
    exit(1)
}
