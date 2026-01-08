//
//  TestRingBuffer.swift
//  DipperAudioEngineCore
//
//  Created by Devin Roth on 2025-12-31.
//

import Darwin
import Foundation
import Testing
@testable import RingBuffer

@Suite
struct TestRingBuffer {

    // Helper to compute capacityFrames based on current implementation:
    // capacityFrames = pageSize / stride(Float32) / channels
    // because DoubleMappedMemory rounds backing to page size.
    func capacityFrames(forChannels channels: Int) -> Int {
        let pageSize = Int(getpagesize())
        return pageSize / MemoryLayout<Float32>.stride / channels
    }

    func makeInterleavedBuffer(frames: Int, channels: Int, incrementingFrom: Float = 0) -> [Float] {
        var buf = [Float](repeating: 0, count: frames * channels)
        var v = incrementingFrom
        for i in 0..<frames {
            for c in 0..<channels {
                buf[i * channels + c] = v
            }
            v += 1
        }
        return buf
    }

    @Test("Init throws when channels == 0")
    func initThrowsForZeroChannels() async throws {
        #expect(throws: RingBufferError.channelsMustBeGreaterThanZero) {
            _ = try RingBuffer(channels: 0, frameRate: 48000)
        }
    }

    @Test("Write throws when frameCount <= 0")
    func writeThrowsForNonPositiveFrameCount() async throws {
        let ringBuffer = try RingBuffer(channels: 2, frameRate: 64)
        let input = [Float](repeating: 0, count: 1 * 2)
        
        #expect(throws: RingBufferError.frameCountMustBeGreaterThanZero) {
            try input.withUnsafeBytes {
                guard let baseAddress = $0.baseAddress else { return }
                try ringBuffer.write(from: baseAddress, frameCount: 0)
            }
        }
    }

    @Test("Write throws when frameCount > capacity")
    func writeThrowsWhenTooLarge() async throws {
        let channels = 2
        let capacity = capacityFrames(forChannels: channels)
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)
        let input = makeInterleavedBuffer(frames: capacity + 1, channels: channels)
        #expect(throws: RingBufferError.frameCountMustBeLessThanEqualToCapacity) {
            try input.withUnsafeBytes {
                guard let baseAddress = $0.baseAddress else { return }
                try ringBuffer.write(from: baseAddress, frameCount: capacity + 1)
            }
        }
    }

    @Test("Read throws when frameCount <= 0")
    func readThrowsForNonPositiveFrameCount() async throws {
        let ringBuffer = try RingBuffer(channels: 2, frameRate: 64)
        var output = [Float](repeating: 0, count: 2)
        #expect(throws: RingBufferError.frameCountMustBeGreaterThanZero) {
            try output.withUnsafeMutableBytes {
                guard let baseAddress = $0.baseAddress else { return }
                try ringBuffer.read(into: baseAddress, frameCount: 0)
            }
        }
    }

    @Test("Read throws when frameCount > capacity")
    func readThrowsWhenTooLarge() async throws {
        let channels = 2
        let capacity = capacityFrames(forChannels: channels)
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)
        var output = [Float](repeating: 0, count: (capacity + 1) * channels)
        #expect(throws: RingBufferError.frameCountMustBeLessThanEqualToCapacity) {
            try output.withUnsafeMutableBytes {
                guard let baseAddress = $0.baseAddress else { return }
                try ringBuffer.read(into: baseAddress, frameCount: capacity + 1)
            }
        }
    }

    @Test("Read throws when not enough available frames")
    func readThrowsWhenNotEnoughAvailable() async throws {
        let channels = 2
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)
        var output = [Float](repeating: 0, count: 4 * channels)
        #expect(throws: RingBufferError.readingTooFastNotEnoughAvailableFrames) {
            try output.withUnsafeMutableBytes {
                guard let baseAddress = $0.baseAddress else { return }
                try ringBuffer.read(into: baseAddress, frameCount: 4)
            }
        }
    }

    @Test("Write throws with dropNew policy when not enough free space")
    func writeThrowsWithDropPolicyOnOverflow() async throws {
        let channels = 2
        let capacity = capacityFrames(forChannels: channels)
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)

        let inputFull = makeInterleavedBuffer(frames: capacity, channels: channels, incrementingFrom: 0)
        try inputFull.withUnsafeBytes {
            guard let baseAddress = $0.baseAddress else { return }
            
            // Fill the buffer fully
            try ringBuffer.write(from: baseAddress, frameCount: capacity)
            
            // Now any additional write should throw for drop policy
            #expect(throws: RingBufferError.writingTooFastNotEnoughAvailableSpace) {
                try ringBuffer.write(from: baseAddress, frameCount: capacity, overflowPolicy: .dropNew)
            }
            
        }
    }

    @Test("Overwrite policy overwrites oldest data and allows write")
    func overwritePolicyAllowsWrite() async throws {
        let channels = 2
        let capacity = capacityFrames(forChannels: channels)
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)

        // Fill the buffer with ascending frame markers
        let first = makeInterleavedBuffer(frames: capacity, channels: channels, incrementingFrom: 1)
        try first.withUnsafeBytes {
            guard let baseAddress = $0.baseAddress else { return }
            try ringBuffer.write(from: baseAddress, frameCount: capacity)
        }

        // Overwrite with next chunk of frames
        let overwriteCount = 1
        let second = makeInterleavedBuffer(frames: overwriteCount, channels: channels, incrementingFrom: 1000)
        try second.withUnsafeBytes {
            guard let baseAddress = $0.baseAddress else { return }
            try ringBuffer.write(from: baseAddress, frameCount: overwriteCount)
        }

        // Read back capacity frames; the first `overwriteCount` frames should be from the latter write
        var output = [Float](repeating: 0, count: capacity * channels)
        try output.withUnsafeMutableBytes {
            guard let baseAddress = $0.baseAddress else { return }
            try ringBuffer.read(into: baseAddress, frameCount: capacity)
        }
        

        // In First In First Out with overwrite, the newest frames appear at the end of the readout.
        // Verify the last `overwriteCount` frames match the second buffer sequence.
        for i in 0..<overwriteCount {
            let frameIndex = (capacity - overwriteCount + i)
            #expect(output[frameIndex * channels] == 1000 + Float(i))
        }
    }

    @Test("Basic write/read roundtrip and wrap-around")
    func roundtripAndWrap() async throws {
        let channels = 2
        let capacity = capacityFrames(forChannels: channels)
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)

        // Write half, read half
        let half = capacity / 2
        let input1 = makeInterleavedBuffer(frames: half, channels: channels, incrementingFrom: 10)
        try input1.withUnsafeBytes {
            guard let baseAddress = $0.baseAddress else { return }
            try ringBuffer.write(from: baseAddress, frameCount: half)
        }

        var output1 = [Float](repeating: 0, count: half * channels)
        try output1.withUnsafeMutableBytes {
            guard let baseAddress = $0.baseAddress else { return }
            try ringBuffer.read(into: baseAddress, frameCount: half)
        }

        for i in 0..<half { #expect(output1[i * channels] == 10 + Float(i)) }

        // Write across the end (wrap): write capacity-1 to force wrap usage
        let across = min(capacity - 1, max(1, capacity / 2))
        let input2 = makeInterleavedBuffer(frames: across, channels: channels, incrementingFrom: 100)
        try input2.withUnsafeBytes {
            guard let baseAddress = $0.baseAddress else { return }
            try ringBuffer.write(from: baseAddress, frameCount: across)
        }

        var output2 = [Float](repeating: 0, count: across * channels)
        try output2.withUnsafeMutableBytes {
            guard let baseAddress = $0.baseAddress else { return }
            try ringBuffer.read(into: baseAddress, frameCount: across)
        }

        for i in 0..<across { #expect(output2[i * channels] == 100 + Float(i)) }
    }

    @Test("availableFrames tracks producer/consumer")
    func availableFramesTracks() async throws {
        let channels = 2
        let capacity = capacityFrames(forChannels: channels)
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)

        #expect(ringBuffer.availableFrames() == 0)

        let numberOfFrames = min(16, capacity)
        let input = makeInterleavedBuffer(frames: numberOfFrames, channels: channels, incrementingFrom: 7)
        try input.withUnsafeBytes {
            guard let baseAddress = $0.baseAddress else { return }
            try ringBuffer.write(from: baseAddress, frameCount: numberOfFrames)
        }

        #expect(ringBuffer.availableFrames() == numberOfFrames)

        var output = [Float](repeating: 0, count: numberOfFrames * channels)
        try output.withUnsafeMutableBytes {
            guard let baseAddress = $0.baseAddress else { return }
            try ringBuffer.read(into: baseAddress, frameCount: numberOfFrames)
        }

        #expect(ringBuffer.availableFrames() == 0)
    }
    
    @Test("Write/read with nil pointers advances indices without copying")
    func nilPointerSkipsCopyButAdvances() async throws {
        let channels = 2
        let capacity = capacityFrames(forChannels: channels)
        let frames = min(8, capacity)
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)

        // Prepare input
        let input = makeInterleavedBuffer(frames: frames, channels: channels, incrementingFrom: 42)
        // Write with non-nil first to have something to read later
        try input.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            try ringBuffer.write(from: base, frameCount: frames)
        }

        // Capture available before a nil read
        let availableBefore = ringBuffer.availableFrames()

        // Read with nil pointer should advance read marker without touching a buffer
        try ringBuffer.read(into: nil, frameCount: frames)
        #expect(ringBuffer.availableFrames() == max(0, availableBefore - frames))

        // Now test writing with nil pointer: should advance write marker but not crash
        let availableBeforeWrite = ringBuffer.availableFrames()
        try ringBuffer.write(from: nil, frameCount: frames)
        #expect(ringBuffer.availableFrames() == availableBeforeWrite + frames)
    }

    @Test("Mix policy adds into destination buffer")
    func mixPolicyAddsSamples() async throws {
        let channels = 2
        let capacity = capacityFrames(forChannels: channels)
        let frames = min(8, capacity)
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)

        // Write first buffer [10, 10], [11, 11], ...
        let first = makeInterleavedBuffer(frames: frames, channels: channels, incrementingFrom: 10)
        try first.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            try ringBuffer.write(from: base, frameCount: frames)
        }

        // Prepare destination pre-filled with constant 1s
        var dest = [Float](repeating: 1, count: frames * channels)

        // Read with mix option should add into dest: result should be first + 1
        try dest.withUnsafeMutableBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            try ringBuffer.read(into: base, frameCount: frames, writeMode: .mix)
        }

        for i in 0..<frames {
            let expected = 10 + Float(i) + 1
            #expect(dest[i * channels] == expected)
            #expect(dest[i * channels + 1] == expected)
        }
    }

    @Test("Overwrite policy replaces destination buffer contents")
    func overwritePolicyReplacesSamples() async throws {
        let channels = 2
        let capacity = capacityFrames(forChannels: channels)
        let frames = min(8, capacity)
        let ringBuffer = try RingBuffer(channels: channels, frameRate: 64)
        // Write known data into ring buffer
        let written = makeInterleavedBuffer(frames: frames, channels: channels, incrementingFrom: 20)
        try written.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            try ringBuffer.write(from: base, frameCount: frames)
        }

        // Prepare destination with non-zero values to ensure overwrite happens
        var dest = [Float](repeating: 999, count: frames * channels)

        // Read with overwrite option should copy exactly the ring contents into dest
        try dest.withUnsafeMutableBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            try ringBuffer.read(into: base, frameCount: frames, writeMode: .overWrite)
        }

        // Validate that dest now equals written
        for i in 0..<frames {
            let expected = 20 + Float(i)
            #expect(dest[i * channels] == expected)
            #expect(dest[i * channels + 1] == expected)
        }
    }
}

