import Foundation
import Testing
@testable import RipDeluxeCore

@Suite("RipDeluxeMCPServer")
struct MCPServerTests {
    private func callJSON(_ server: RipDeluxeMCPServer, id: Int, method: String, params: [String: Any] = [:]) throws -> [String: Any] {
        let reqData = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        let line = try #require(String(data: reqData, encoding: .utf8))
        let respLine = try #require(server.handleRequestLine(line))
        let respData = try #require(respLine.data(using: .utf8))
        return try #require(try JSONSerialization.jsonObject(with: respData) as? [String: Any])
    }

    @Test("Handles initialize, tools/list, and all 7 tool calls")
    func fullMCPLifecycle() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("RipDeluxeMCPTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Build synthetic binary with font + ILBM + audio + palette
        var blob = Data(repeating: 0x00, count: 64)
        let fontOffset = 0
        blob[0] = 0xFF; blob[2] = 0x81; blob[4] = 0xFF
        let ilbmOffset = blob.count
        let ilbm = try IFFWriter.encodeILBM(
            width: 16, height: 8, nPlanes: 1,
            palette: [RGBColor(r: 0, g: 0, b: 0), RGBColor(r: 255, g: 255, b: 255)],
            indexedPixels: [UInt8](repeating: 1, count: 16 * 8)
        )
        blob.append(ilbm)
        let audioOffset = blob.count
        blob.append(Data((0..<128).map { UInt8(bitPattern: Int8(($0 % 32) - 16)) }))

        let binURL = tmp.appendingPathComponent("fixture.bin")
        try blob.write(to: binURL)

        let server = RipDeluxeMCPServer()

        // initialize
        let initResp = try callJSON(server, id: 1, method: "initialize", params: ["protocolVersion": "2025-03-26"])
        let initResult = try #require(initResp["result"] as? [String: Any])
        #expect(initResult["protocolVersion"] as? String == "2025-03-26")

        // tools/list
        let listResp = try callJSON(server, id: 2, method: "tools/list")
        let tools = try #require((listResp["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(tools.count == 7)

        // inspect_binary
        let inspectResp = try callJSON(server, id: 3, method: "tools/call", params: ["name": "inspect_binary", "arguments": ["path": binURL.path]])
        #expect((inspectResp["result"] as? [String: Any])?["isError"] as? Bool == false)

        // scan_entropy_and_signatures
        let scanResp = try callJSON(server, id: 4, method: "tools/call", params: ["name": "scan_entropy_and_signatures", "arguments": ["path": binURL.path]])
        let scanText = try #require(((scanResp["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String)
        #expect(scanText.contains("FORM ILBM"))

        // find_palettes
        let palResp = try callJSON(server, id: 5, method: "tools/call", params: ["name": "find_palettes", "arguments": ["path": binURL.path]])
        #expect((palResp["result"] as? [String: Any])?["isError"] as? Bool == false)

        // render_planar -> returns PNG base64 image block + writes .png and .iff
        let pngOut = tmp.appendingPathComponent("font.png")
        let iffOut = tmp.appendingPathComponent("font.iff")
        let renderResp = try callJSON(server, id: 6, method: "tools/call", params: [
            "name": "render_planar",
            "arguments": [
                "path": binURL.path,
                "offset": fontOffset,
                "width": 8,
                "height": 7,
                "bitplanes": 1,
                "layout": "bitmapFont1Bpl",
                "output_path": pngOut.path,
                "iff_output_path": iffOut.path
            ]
        ])
        let renderContent = try #require((renderResp["result"] as? [String: Any])?["content"] as? [[String: Any]])
        let imgBlock = try #require(renderContent.first(where: { $0["type"] as? String == "image" }))
        let b64 = try #require(imgBlock["data"] as? String)
        #expect(b64.hasPrefix("iVBORw0KGgo")) // PNG signature
        #expect(FileManager.default.fileExists(atPath: pngOut.path))
        #expect(FileManager.default.fileExists(atPath: iffOut.path))

        // extract_container
        let carvedOut = tmp.appendingPathComponent("carved.iff")
        let carveResp = try callJSON(server, id: 7, method: "tools/call", params: [
            "name": "extract_container",
            "arguments": ["path": binURL.path, "offset": ilbmOffset, "output_path": carvedOut.path]
        ])
        #expect((carveResp["result"] as? [String: Any])?["isError"] as? Bool == false)
        #expect(try Data(contentsOf: carvedOut) == ilbm)

        // export_audio
        let svxOut = tmp.appendingPathComponent("sfx.8svx")
        let wavOut = tmp.appendingPathComponent("sfx.wav")
        let audioResp = try callJSON(server, id: 8, method: "tools/call", params: [
            "name": "export_audio",
            "arguments": [
                "path": binURL.path, "offset": audioOffset, "length": 128, "period": 358,
                "svx_output_path": svxOut.path, "wav_output_path": wavOut.path
            ]
        ])
        #expect((audioResp["result"] as? [String: Any])?["isError"] as? Bool == false)
        #expect(FileManager.default.fileExists(atPath: svxOut.path))
        #expect(FileManager.default.fileExists(atPath: wavOut.path))

        // apply_recipe
        let recipeURL = tmp.appendingPathComponent("test.ripdeluxe.json")
        let recipe = RipRecipe(sourceFileName: "fixture.bin", bookmarks: [
            RipBookmark(name: "font", kind: .planar, planarParams: PlanarParams(offset: 0, width: 8, height: 7, bitplanes: 1, layout: .bitmapFont1Bpl))
        ])
        try recipe.encodeJSON().write(to: recipeURL)
        let outDir = tmp.appendingPathComponent("batch")
        let recipeResp = try callJSON(server, id: 9, method: "tools/call", params: [
            "name": "apply_recipe",
            "arguments": ["binary_path": binURL.path, "recipe_path": recipeURL.path, "output_dir": outDir.path]
        ])
        #expect((recipeResp["result"] as? [String: Any])?["isError"] as? Bool == false)
        #expect(FileManager.default.fileExists(atPath: outDir.appendingPathComponent("font.iff").path))

        // bounds error handling
        let errResp = try callJSON(server, id: 10, method: "tools/call", params: [
            "name": "render_planar",
            "arguments": ["path": binURL.path, "offset": 999999, "width": 16, "height": 16]
        ])
        #expect((errResp["result"] as? [String: Any])?["isError"] as? Bool == true)
    }
}
