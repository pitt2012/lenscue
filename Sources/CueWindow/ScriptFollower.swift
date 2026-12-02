import Foundation

struct ScriptFollower {
    let lines: [String]
    private let matchingLines: [[Character]]
    private let lineUnits: [Int]
    private var previousText: [Character] = []
    private var observedUnits = 0
    private var spokenProgress = 0
    private(set) var position = 0

    init(_ script: String) {
        var phrases: [String] = []
        var phrase = ""
        for character in script {
            if character.isNewline {
                Self.append(phrase, to: &phrases)
                phrase = ""
                continue
            }
            phrase.append(character)
            if "。！？；!?;".contains(character) || (phrase.count >= 18 && "，、：,:".contains(character)) || phrase.count >= 28 {
                Self.append(phrase, to: &phrases)
                phrase = ""
            }
        }
        Self.append(phrase, to: &phrases)
        lines = phrases
        matchingLines = phrases.map(Self.normalized)
        lineUnits = matchingLines.map { max(1, Self.units(in: $0)) }
    }

    mutating func move(by offset: Int) {
        guard !lines.isEmpty else { return }
        position = min(max(position + offset, 0), lines.count - 1)
        previousText = []
        spokenProgress = 0
    }

    mutating func follow(_ transcript: String, isFinal: Bool) {
        guard !lines.isEmpty else { return }
        let words = Self.normalized(transcript)
        let count = Self.units(in: words)
        let newUnits = max(0, count - observedUnits)
        spokenProgress += newUnits

        // An interim result replaces the previous one for the same phrase.
        // Only count its new units, even when the recognizer revises earlier words.
        let tail = Array((previousText + words.suffix(14)).suffix(14))
        if isFinal {
            previousText = tail
            observedUnits = 0
        } else {
            observedUnits = max(observedUnits, count)
        }

        guard newUnits > 0, position + 1 < lines.count else { return }
        if let anchor = findAnchor(in: tail) {
            if anchor.line >= position {
                position = anchor.line
                spokenProgress = anchor.units
            } else {
                spokenProgress = min(spokenProgress, anchor.units - lineUnits[anchor.line])
            }
        }

        while position + 1 < lines.count {
            let length = lineUnits[position]
            let lead = min(2, length / 5)
            guard spokenProgress >= length - lead else { break }
            // Carry the consumed length forward, including any small display lead.
            spokenProgress -= length
            position += 1
        }
    }

    private static func append(_ text: String, to lines: inout [String]) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !normalized(trimmed).isEmpty { lines.append(trimmed) }
    }

    private static func normalized(_ text: String) -> [Character] {
        text.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "zh_CN"))
            .filter { $0.isLetter || $0.isNumber }
            .map { $0 }
    }

    private static func units(in characters: some Sequence<Character>) -> Int {
        var total = 0
        var latinLength = 0
        for character in characters {
            if character.isASCII && character.isLetter {
                latinLength += 1
            } else {
                total += (latinLength + 2) / 3 + 1
                latinLength = 0
            }
        }
        return total + (latinLength + 2) / 3
    }

    // Unique text matches correct drift. Advancing by speech units works even without one.
    private func findAnchor(in spoken: [Character]) -> (line: Int, units: Int)? {
        guard spoken.count >= 5 else { return nil }
        for length in stride(from: spoken.count, through: 5, by: -1) {
            let snippet = spoken.suffix(length)
            var candidate: (line: Int, units: Int)?
            for index in max(0, position - 1)...min(lines.count - 1, position + 8) {
                let line = matchingLines[index]
                guard line.count >= length else { continue }
                for start in 0...(line.count - length) {
                    let end = start + length
                    guard snippet.elementsEqual(line[start..<end]) else { continue }
                    guard candidate == nil else { return nil }
                    candidate = (index, Self.units(in: line.prefix(end)))
                }
            }
            if let candidate { return candidate }
        }
        return nil
    }
}
