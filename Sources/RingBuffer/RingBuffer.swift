//
//  RingBuffer.swift
//  DipperAudioEngineCore
//
//  Created by Devin Roth on 2025-12-28.
//
import Foundation
import Darwin
import Synchronization
import DoubleMappedMemory

/// Double-mapped SPSC ring buffer for interleaved Float32 audio.
public final class RingBuffer: @unchecked Sendable {

    let channels: Int
    let frameRate: Double

    /// Capacity in frames (for ONE half of the double mapping).
    let capacityFrames: Int
    let capacityMask: Int

    let doubleMappedMemory: DoubleMappedMemory

    /// Atomic frame counters
    let writeLocationAtomic = Atomic<UInt64>(0)
    let readLocationAtomic  = Atomic<UInt64>(0)

    public init(channels: Int, frameRate: Double) throws {
        guard channels > 0 else { throw RingBufferError.channelsMustBeGreaterThanZero }
        guard frameRate > 0 else { throw RingBufferError.frameRateMustBeGreaterThanZero }
        self.channels = channels
        self.frameRate = frameRate

        // ~1 second of audio (minimum) rounded up to page size by DoubleMappedMemory.
        let minBytes = Int(frameRate) * channels * MemoryLayout<Float32>.stride
        self.doubleMappedMemory = try DoubleMappedMemory(minBytes: minBytes)

        // Capacity is whatever fits in ONE half (backingBytes) as frames.
        self.capacityFrames = doubleMappedMemory.backingBytes / MemoryLayout<Float32>.stride / channels
        guard self.capacityFrames > 0 && (self.capacityFrames & (self.capacityFrames - 1)) == 0 else {
            throw RingBufferError.capacityNotPowerOfTwo
        }
        
        // For fast ring indexing, require a power-of-two capacity and precompute a mask.
        self.capacityMask = self.capacityFrames - 1
    }
}

