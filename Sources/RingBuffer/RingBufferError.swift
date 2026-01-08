//
//  RingBufferError.swift
//  DipperAudioEngineCore
//
//  Created by Devin Roth on 2025-12-31.
//

import Foundation

enum RingBufferError: Error, Equatable {
    case channelsMustBeGreaterThanZero
    case frameRateMustBeGreaterThanZero
    case frameCountMustBeGreaterThanZero
    case frameCountMustBeLessThanEqualToCapacity
    case readingTooFastNotEnoughAvailableFrames
    case writingTooFastNotEnoughAvailableSpace
    case capacityNotPowerOfTwo
}
