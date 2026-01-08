//
//  TestDoubleMappedMemory.swift
//  DipperAudioEngineCore
//
//  Created by Devin Roth on 2025-12-30.
//

import Darwin
import Foundation
import Testing
@testable import DoubleMappedMemory

@Suite("DoubleMappedMemory")
struct TestDoubleMappedMemory {

    // MARK: - Helpers

    /// Best-effort FD count for this process (macOS-only-ish). Not perfectly stable if other threads open fds.
    private func openFDCount(maxFD: Int32 = 4096) -> Int {
        var count = 0
        for fd in 0..<maxFD {
            if fcntl(fd, F_GETFD) != -1 {
                count += 1
            }
        }
        return count
    }
    
    // MARK: - Initializer
    @Test
    func testInvalidSize() throws {
        #expect(throws: DoubleMappedMemoryError.invalidSize(0)) {
            try DoubleMappedMemory(minBytes: 0)
        }
    }

    // MARK: - Core correctness

    @Test
    func backingBytesIsPageAligned() throws {
        let region = try DoubleMappedMemory(minBytes: 1)
        let pageSize = Int(getpagesize())
        #expect(region.backingBytes % pageSize == 0)
    }

    @Test
    func doubleMappingAliasesMemory() throws {
        let region = try DoubleMappedMemory(minBytes: 4096)

        let p = region.baseAddress.assumingMemoryBound(to: UInt32.self)
        let offset = region.backingBytes / MemoryLayout<UInt32>.size

        p[0] = 0xDEADBEEF
        #expect(p[offset] == 0xDEADBEEF)

        // cleanup write
        p[0] = 0
    }

    @Test
    func contiguousAccessAcrossBoundary() throws {
        let region = try DoubleMappedMemory(minBytes: 4096)
        let floats = region.baseAddress.assumingMemoryBound(to: Float32.self)

        let count = region.backingBytes / MemoryLayout<Float32>.size
        #expect(count >= 16) // sanity

        let start = count - 8

        // Write 16 floats starting 8 floats before the end of the first half.
        for i in 0..<16 {
            floats[start + i] = Float32(i)
        }

        // The last 8 floats should appear at the beginning (mirrored wrap).
        for i in 0..<8 {
            #expect(floats[i] == Float32(i + 8))
        }
    }

    // MARK: - Leak and lifecycle sanity. Not Fool proof.

    @Test
    func deinitRuns() throws {
        weak var weakRef: DoubleMappedMemory?

        do {
            let region = try DoubleMappedMemory(minBytes: 4096)
            weakRef = region
            #expect(weakRef != nil)
        }

        // If deinit ran and no cycle exists, weakRef should clear.
        #expect(weakRef == nil)
    }

    @Test
    func repeatedCreateDestroyDoesNotCrash() throws {
        // If munmap/close were missing, this usually crashes or hits limits quickly.
        for _ in 0..<10_000 {
            _ = try DoubleMappedMemory(minBytes: 4096)
        }
        #expect(true)
    }
}
