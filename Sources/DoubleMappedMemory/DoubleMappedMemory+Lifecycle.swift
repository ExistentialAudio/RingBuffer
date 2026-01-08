//
//  DoubleMappedMemory+Lifecycle.swift
//  RingBuffer
//
//  Created by Devin Roth on 2026-01-07.
//

import Darwin
import Foundation

extension DoubleMappedMemory {
    
    struct DoubleMappedMemoryInfo {
        let baseAddress: UnsafeMutableRawPointer
        let backingBytes: Int
        let totalMapBytes: Int
        let fd: Int32
        let backingPath: String
    }
    
    static func create(minBytes: Int) throws -> DoubleMappedMemoryInfo {
        guard minBytes > 0 else {
            throw DoubleMappedMemoryError.invalidSize(minBytes)
        }

        // Get Page Size
        // pageSize is guaranteed to be power-of-two on macOS.
        // This is relied upon by the bit-mask rounding below.
        let pageSize = Int(getpagesize())
        guard pageSize > 0 && (pageSize & (pageSize - 1)) == 0 else {
            throw DoubleMappedMemoryError.pageSizeNotPowerOfTwo
        }
        

        // Round up to nearest Page Size
        let backingBytes = (minBytes + pageSize - 1) & ~(pageSize - 1)
        let totalMapBytes = backingBytes * 2

        // Create file handle
        var tmpl = Array("/tmp/rb-XXXXXX".utf8CString)
        let fd = mkstemp(&tmpl)
        guard fd >= 0 else { try throwPOSIX(.EIO) }

        var shouldCloseFD = true
        defer { if shouldCloseFD { close(fd) } }

        // Unlink file immediately but keep fd
        try tmpl.withUnsafeBufferPointer {
            guard let baseAddress = $0.baseAddress else { try throwPOSIX() }
            guard unlink(baseAddress) == 0 else { try throwPOSIX() }
        }

        // get the path string
        let backingPath: String = try tmpl.withUnsafeBufferPointer {
            guard let backingPathCString = $0.baseAddress else { try throwPOSIX() }
            let backingPath = String(cString: backingPathCString)
            guard ftruncate(fd, off_t(backingBytes)) == 0 else { try throwPOSIX() }
            return backingPath
        }

        // Reserve the address.
        let baseAddress = mmap(nil,
                             totalMapBytes,
                             PROT_NONE,
                             MAP_PRIVATE | MAP_ANON,
                             -1,
                             0)
        guard baseAddress != MAP_FAILED, let baseAddress else { try throwPOSIX(.ENOMEM) }

        var shouldUnmap = true
        defer {
            if shouldUnmap {
                munmap(baseAddress, totalMapBytes)
            }
        }

        // Map first half
        let firstMap = mmap(baseAddress,
                            backingBytes,
                            PROT_READ | PROT_WRITE,
                            MAP_SHARED | MAP_FIXED,
                            fd,
                            0)
        guard firstMap != MAP_FAILED else { try throwPOSIX()}

        // Map second half mirrored
        let secondAddress = baseAddress.advanced(by: backingBytes)
        let secondMap = mmap(secondAddress,
                             backingBytes,
                             PROT_READ | PROT_WRITE,
                             MAP_SHARED | MAP_FIXED,
                             fd,
                             0)
        guard secondMap != MAP_FAILED else { try throwPOSIX() }

        shouldUnmap = false
        shouldCloseFD = false
        
        return DoubleMappedMemoryInfo(
            baseAddress: baseAddress,
            backingBytes: backingBytes,
            totalMapBytes: totalMapBytes,
            fd: fd,
            backingPath: backingPath)
    }
    
    
    // Only call on deinit
    func destroy() {
        munmap(baseAddress, totalMapBytes)
        close(fd)
    }
}
