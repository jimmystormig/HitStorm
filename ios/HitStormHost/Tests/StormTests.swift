import Metal
import XCTest

final class StormTests: XCTestCase {
    /// The app compiles the shader when it runs, so Xcode doesn't find mistakes in it.
    @MainActor func testShaderCompiles() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let library = try device.makeLibrary(source: Storm.shader, options: nil)
        XCTAssertEqual(Set(library.functionNames), ["corner", "storm"])
    }
}
