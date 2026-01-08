//
//  RingBuffer+Enum.swift
//  RingBuffer
//
//  Created by Devin Roth on 2026-01-07.
//




public enum OverflowPolicy: Sendable {
    case dropNew
    case overwriteOld
}


public enum WriteMode {
    case overWrite
    case mix
}
