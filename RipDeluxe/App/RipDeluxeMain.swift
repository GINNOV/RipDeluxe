import Foundation
import RipDeluxeCore

@main
enum RipDeluxeMain {
    static func main() {
        if CommandLine.arguments.contains("--mcp-server") {
            RipDeluxeMCPServer.runStdio()
        }
        RipDeluxeApp.main()
    }
}
