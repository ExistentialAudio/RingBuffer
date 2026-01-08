//
//  DoubleMappedMemory.swift
//  DipperAudioEngineCore
//
//  Created by Devin Roth on 2025-12-30.
//

import Darwin
import Foundation

/// A double-mapped virtual memory region:
/// [0..<backingBytes] and [backingBytes..<2*backingBytes] map to the same physical storage.
public final class DoubleMappedMemory: @unchecked Sendable {

    public let baseAddress: UnsafeMutableRawPointer
    public let backingBytes: Int
    public let totalMapBytes: Int
    public let fd: Int32
    public let backingPath: String

    public init(minBytes: Int) throws {
        let doubleMappedMemoryInfo = try DoubleMappedMemory.create(minBytes: minBytes)
        
        self.baseAddress = doubleMappedMemoryInfo.baseAddress
        self.backingBytes = doubleMappedMemoryInfo.backingBytes
        self.totalMapBytes = doubleMappedMemoryInfo.totalMapBytes
        self.fd = doubleMappedMemoryInfo.fd
        self.backingPath = doubleMappedMemoryInfo.backingPath
    }

    deinit {
        destroy()
    }
}

