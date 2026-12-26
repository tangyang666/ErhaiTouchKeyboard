// SPDX-License-Identifier: BSD-2-Clause-Patent
// Values for the top bar and its offscreen fixtures. This palette has no IPC listener.
import Darwin
import Foundation

public struct OPDCandidateSnapshot: Codable, Equatable, Sendable {
    public let isComposing: Bool
    public let isAsciiMode: Bool
    public let preedit: String
    public let caretIndex: Int
    public let candidates: [String]
    public let highlightedIndex: Int
    public let page: Int
    public let isLastPage: Bool
    public let generation: UInt64

    public init(
        isComposing: Bool = false,
        isAsciiMode: Bool = false,
        preedit: String = "",
        caretIndex: Int = 0,
        candidates: [String] = [],
        highlightedIndex: Int = 0,
        page: Int = 0,
        isLastPage: Bool = true,
        generation: UInt64 = 0
    ) {
        self.isComposing = isComposing
        self.isAsciiMode = isAsciiMode
        self.preedit = preedit
        self.caretIndex = caretIndex
        self.candidates = candidates
        self.highlightedIndex = highlightedIndex
        self.page = page
        self.isLastPage = isLastPage
        self.generation = generation
    }

    public static let empty = OPDCandidateSnapshot()
}

public enum OPDIMEMessage: Codable, Equatable, Sendable {
    // ErhaiPinyin -> ErhaiKeyboard
    case candidateUpdate(OPDCandidateSnapshot)
    case imePong
    case toggleVirtualKeyboard

    // ErhaiKeyboard -> ErhaiPinyin
    case keyboardState(visible: Bool, isDocked: Bool)
    case externalKeyboardState(connected: Bool)
    case selectCandidate(index: Int, generation: UInt64)
    case pageChange(delta: Int, generation: UInt64)
    case commitRaw(generation: UInt64)
    case clearComposition
    case imePing
}
