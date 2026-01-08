//
//  RingBuffer+Helpers.swift
//  DipperAudioEngineCore
//
//  Created by Devin Roth on 2025-12-31.
//

import Foundation
import Darwin
import Synchronization
import Accelerate

extension RingBuffer {
    /// How many frames are currently available to read.
    public func availableFrames() -> Int {
        let writeLocation = writeLocationAtomic.load(ordering: .acquiring)
        let readLocation = readLocationAtomic.load(ordering: .acquiring)

        let available = writeLocation &- readLocation

        return min(Int(available), capacityFrames)
    }

    /// Write interleaved Float32 frames into the ring.
    public func write(from interleavedBuffer: UnsafeRawPointer?, frameCount: Int, overflowPolicy: OverflowPolicy = .overwriteOld) throws {
        guard frameCount > 0 else { throw RingBufferError.frameCountMustBeGreaterThanZero }
        guard frameCount <= capacityFrames else { throw RingBufferError.frameCountMustBeLessThanEqualToCapacity }
        
        let bytesToWrite = frameCount * channels * MemoryLayout<Float32>.stride

        var writeLocation = writeLocationAtomic.load(ordering: .relaxed)
        let readLocation = readLocationAtomic.load(ordering: .acquiring)

        let usedRaw = writeLocation &- readLocation
        let used = min(usedRaw, UInt64(capacityFrames))
        let free = UInt64(capacityFrames) &- used

        if UInt64(frameCount) > free {
            switch overflowPolicy {
            case .dropNew:
                throw RingBufferError.writingTooFastNotEnoughAvailableSpace
                
            case .overwriteOld:
                // Advance read to make room for the newest data.
                // Move readLocation forward by the overflow amount.
                // This is handled in the read method.
                break
            }
        }

        // Compute wrapped offset into the *first half*.
        let writeOffsetBytes = Int(writeLocation & UInt64(capacityMask)) * channels * MemoryLayout<Float32>.stride

        let dst = doubleMappedMemory.baseAddress.advanced(by: writeOffsetBytes)

        // If there is no buffer supplied let's just skip the memcpy part and move the location
        if let interleavedBuffer {
            memcpy(dst, interleavedBuffer, bytesToWrite)
        }

        // Publish write (release) after copy completes.
        writeLocation &+= UInt64(frameCount)
        writeLocationAtomic.store(writeLocation, ordering: .releasing)
    }

    /// Read interleaved Float32 frames from the ring into `interleavedBuffer`.
    public func read(into interleavedBuffer: UnsafeMutableRawPointer?, frameCount: Int, writeMode: WriteMode = .overWrite) throws {
        guard frameCount > 0 else { throw RingBufferError.frameCountMustBeGreaterThanZero }
        guard frameCount <= capacityFrames else { throw RingBufferError.frameCountMustBeLessThanEqualToCapacity }

        let writeLocation = writeLocationAtomic.load(ordering: .acquiring)
        var readLocation = readLocationAtomic.load(ordering: .relaxed)
        
        if writeLocation &- readLocation > UInt64(capacityFrames) {
            // overrun: writer lapped reader, drop old data
            readLocation = writeLocation &- UInt64(capacityFrames)
            readLocationAtomic.store(readLocation, ordering: .releasing)
        }

        let availableFrames = writeLocation &- readLocation
        if availableFrames < frameCount { throw RingBufferError.readingTooFastNotEnoughAvailableFrames}

        let bytesToRead = frameCount * channels * MemoryLayout<Float32>.stride
        let readOffsetBytes = Int(readLocation & UInt64(capacityMask)) * channels * MemoryLayout<Float32>.stride

        let src = doubleMappedMemory.baseAddress.advanced(by: readOffsetBytes)

        // If there is no buffer supplied let's just skip the memcpy part and move the location
        if let interleavedBuffer {
            switch writeMode {
            case .overWrite:
                memcpy(interleavedBuffer, src, bytesToRead)
            case .mix:
                // Mix (add) the source samples into the destination buffer.
                // Bind raw pointers to Float for Accelerate APIs.
                let elementCount = vDSP_Length(frameCount * channels)
                let srcFloats = src.assumingMemoryBound(to: Float.self)
                let dstFloats = interleavedBuffer.assumingMemoryBound(to: Float.self)
                vDSP_vadd(srcFloats, 1, dstFloats, 1, dstFloats, 1, elementCount)
            }
        }
        

        readLocation &+= UInt64(frameCount)
        self.readLocationAtomic.store(readLocation, ordering: .releasing)
    }
}
