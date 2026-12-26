// SPDX-License-Identifier: BSD-2-Clause-Patent
// Native macOS 27 QuickType Prediction Engine (backed by NSSpellChecker + inline predictions)

import AppKit
import Foundation

// -----------------------------------------------------------------------------
// 1. Native macOS 27 QuickType Prediction & Autocorrect Engine
// -----------------------------------------------------------------------------
@MainActor
final class OPDQuickTypeEngine {
    private(set) var candidates: [String] = []
    private(set) var currentPartialWord: String = ""
    var onCandidatesUpdated: (([String]) -> Void)?

    private var spellDocTag: Int = 0
    private var requestSeq: Int = 0
    private var debounceWork: DispatchWorkItem?

    init() {
        spellDocTag = NSSpellChecker.uniqueSpellDocumentTag()
    }

    deinit {
        let tag = spellDocTag
        DispatchQueue.main.async {
            NSSpellChecker.shared.closeSpellDocument(withTag: tag)
        }
    }

    func clear() {
        requestSeq &+= 1
        debounceWork?.cancel()
        currentPartialWord = ""
        if !candidates.isEmpty {
            candidates = []
            onCandidatesUpdated?([])
        }
    }

    /// Update QuickType suggestions asynchronously from the text preceding the caret.
    /// Strictly disabled for passwords, Chinese IME (handled by OPDInputMethod candidate bar),
    /// terminal/code editors, and URL bars (per Apple HI spec).
    func updateContext(
        _ textBeforeCursor: String,
        isPassword: Bool = false,
        isChinese: Bool = false,
        isTerminal: Bool = false,
        isURL: Bool = false
    ) {
        requestSeq &+= 1
        debounceWork?.cancel()
        guard !isPassword, !isChinese, !isTerminal, !isURL else {
            clear()
            return
        }
        let trimmed = textBeforeCursor
        guard !trimmed.isEmpty else {
            clear()
            return
        }

        // Extract trailing partial word (ASCII letters / apostrophe)
        var wordStart = trimmed.endIndex
        while wordStart > trimmed.startIndex {
            let prev = trimmed.index(before: wordStart)
            let ch = trimmed[prev]
            if ch.isLetter || ch == "'" {
                wordStart = prev
            } else {
                break
            }
        }
        let partial = String(trimmed[wordStart..<trimmed.endIndex])
        currentPartialWord = partial

        // Debounce (75 ms) so rapid 25 ms 2-thumb rollover bursts coalesce without triggering
        // AppleSpell XPC mid-rollover (e.g. right after spacebar).
        let work = DispatchWorkItem { [weak self] in
            self?.queryNativeSpellChecker(fullText: trimmed, partial: partial)
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.075, execute: work)
    }

    private func queryNativeSpellChecker(fullText: String, partial: String) {
        requestSeq &+= 1
        let seq = requestSeq
        let nsStr = fullText as NSString
        let totalLen = nsStr.length
        guard totalLen > 0 else {
            applyCandidates([], seq: seq)
            return
        }

        let partialLen = (partial as NSString).length
        let wordRange = NSRange(location: max(0, totalLen - partialLen), length: partialLen)
        let tag = spellDocTag

        // Request Apple native on-device Transformer inline predictions + spelling corrections + completions
        var opts: [NSSpellChecker.OptionKey: Any] = [:]
        if #available(macOS 14.0, *) {
            opts[NSSpellChecker.OptionKey.generateInlinePredictionsKey] = true
        }
        let types: NSTextCheckingResult.CheckingType = [.spelling, .correction]
        let selectedRange = NSRange(location: totalLen, length: 0)

        NSSpellChecker.shared.requestCandidates(
            forSelectedRange: selectedRange,
            in: fullText,
            types: types.rawValue,
            options: opts,
            inSpellDocumentWithTag: tag
        ) { [weak self] _, results in
            var out: [String] = []
            var seen = Set<String>()

            func push(_ s: String) {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty, t.count <= 24, seen.insert(t.lowercased()).inserted else { return }
                out.append(t)
            }

            // Slot 0: quoted literal if user is mid-word (exact iPadOS QuickType convention: `"probe" | probes | probed`)
            if !partial.isEmpty {
                push(partial)
            }
            for r in results {
                if let rep = r.replacementString {
                    push(rep)
                }
                if out.count >= 4 { break }
            }

            // Supplement with native NSSpellChecker completions & guesses when mid-word
            if !partial.isEmpty && out.count < 3 && wordRange.location + wordRange.length <= totalLen {
                if let corr = NSSpellChecker.shared.correction(forWordRange: wordRange, in: fullText, language: "en", inSpellDocumentWithTag: tag) {
                    push(corr)
                }
                if let comps = NSSpellChecker.shared.completions(forPartialWordRange: wordRange, in: fullText, language: "en", inSpellDocumentWithTag: tag) {
                    for c in comps.prefix(4) {
                        push(c)
                        if out.count >= 3 { break }
                    }
                }
                if out.count < 3, let guesses = NSSpellChecker.shared.guesses(forWordRange: wordRange, in: fullText, language: "en", inSpellDocumentWithTag: tag) {
                    for g in guesses.prefix(3) {
                        push(g)
                        if out.count >= 3 { break }
                    }
                }
            }

            let final3 = Array(out.prefix(3))
            Task { @MainActor [weak self] in
                self?.applyCandidates(final3, seq: seq)
            }
        }
    }

    private func applyCandidates(_ list: [String], seq: Int) {
        guard seq == requestSeq else { return }
        if candidates != list {
            candidates = list
            onCandidatesUpdated?(list)
        }
    }
}
