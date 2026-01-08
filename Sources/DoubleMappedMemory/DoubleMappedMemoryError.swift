//
//  DoubleMappedMemoryError.swift
//  DipperAudioEngineCore
//
//  Created by Devin Roth on 2025-12-30.
//

import Darwin
import Foundation

enum DoubleMappedMemoryError: Error, Equatable {
    case invalidSize(Int)
    case pageSizeNotPowerOfTwo
}

@inline(__always)
func throwPOSIX(_ fallback: POSIXErrorCode = .EINVAL) throws -> Never {
    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? fallback)
}
