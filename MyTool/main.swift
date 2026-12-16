import Foundation

var cli = CLI()
do { try cli.run(Array(CommandLine.arguments.dropFirst())) }
catch {
    FileHandle.standardError.write(Data(cli.colors.diagnostic(error).utf8))
    exit(1)
}
