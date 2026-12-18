import Foundation

/// Generates plausible English base-form (lemma) candidates for inflected words.
public enum LemmaNormalizer {
    private static let irregulars: [String: [String]] = [
        "was": ["be"], "were": ["be"], "been": ["be"], "being": ["be"], "am": ["be"], "is": ["be"], "are": ["be"],
        "had": ["have"], "has": ["have"], "having": ["have"],
        "did": ["do"], "does": ["do"], "doing": ["do"], "done": ["do"],
        "went": ["go"], "gone": ["go"], "going": ["go"], "goes": ["go"],
        "came": ["come"], "coming": ["come"],
        "saw": ["see"], "seen": ["see"], "seeing": ["see"],
        "made": ["make"], "making": ["make"],
        "took": ["take"], "taken": ["take"], "taking": ["take"],
        "got": ["get"], "gotten": ["get"], "getting": ["get"],
        "gave": ["give"], "given": ["give"], "giving": ["give"],
        "found": ["find"], "finding": ["find"],
        "thought": ["think"], "thinking": ["think"],
        "told": ["tell"], "telling": ["tell"],
        "became": ["become"], "becoming": ["become"],
        "left": ["leave"], "leaving": ["leave"],
        "felt": ["feel"], "feeling": ["feel"],
        "brought": ["bring"], "bringing": ["bring"],
        "began": ["begin"], "begun": ["begin"], "beginning": ["begin"],
        "kept": ["keep"], "keeping": ["keep"],
        "held": ["hold"], "holding": ["hold"],
        "wrote": ["write"], "written": ["write"], "writing": ["write"],
        "stood": ["stand"], "standing": ["stand"],
        "heard": ["hear"], "hearing": ["hear"],
        "met": ["meet"], "meeting": ["meet"],
        "ran": ["run"], "running": ["run"],
        "paid": ["pay"], "paying": ["pay"],
        "spoke": ["speak"], "spoken": ["speak"], "speaking": ["speak"],
        "read": ["read"], "reading": ["read"],
        "grew": ["grow"], "grown": ["grow"], "growing": ["grow"],
        "knew": ["know"], "known": ["know"], "knowing": ["know"],
        "understood": ["understand"], "understanding": ["understand"],
        "built": ["build"], "building": ["build"],
        "spent": ["spend"], "spending": ["spend"],
        "caught": ["catch"], "catching": ["catch"],
        "taught": ["teach"], "teaching": ["teach"],
        "bought": ["buy"], "buying": ["buy"],
        "sought": ["seek"], "seeking": ["seek"],
        "lost": ["lose"], "losing": ["lose"],
        "sent": ["send"], "sending": ["send"],
        "better": ["good", "well"], "best": ["good", "well"],
        "worse": ["bad", "badly"], "worst": ["bad", "badly"],
        "more": ["much", "many"], "most": ["much", "many"],
        "less": ["little"], "least": ["little"],
        "further": ["far"], "farther": ["far"], "furthest": ["far"], "farthest": ["far"],
        "children": ["child"], "men": ["man"], "women": ["woman"], "people": ["person"],
        "mice": ["mouse"], "feet": ["foot"], "teeth": ["tooth"], "criteria": ["criterion"],
        "phenomena": ["phenomenon"], "analyses": ["analysis"], "indices": ["index"]
    ]

    /// Returns ordered unique candidate base forms (excluding the original normalized query).
    public static func candidates(for rawWord: String) -> [String] {
        let word = rawWord.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard word.count >= 2 else { return [] }

        var result: [String] = []
        var seen: Set<String> = [word]

        func add(_ candidate: String) {
            guard candidate.count >= 2, !seen.contains(candidate) else { return }
            seen.insert(candidate)
            result.append(candidate)
        }

        if let mapped = irregulars[word] {
            for base in mapped {
                add(base)
            }
        }

        // Progressive (-ing)
        if word.hasSuffix("ing"), word.count > 4 {
            let stem = String(word.dropLast(3))
            add(stem)
            add(stem + "e")
            if stem.count >= 2 {
                let last = stem.last!
                if hasDoubleTrailingConsonant(stem) {
                    add(String(stem.dropLast()))
                }
                if last == "y" {
                    add(String(stem.dropLast()) + "ie")
                }
            }
            if stem.hasSuffix("ck") {
                add(String(stem.dropLast()))
            }
        }

        // Past tense / participle (-ed)
        if word.hasSuffix("ied"), word.count > 4 {
            add(String(word.dropLast(3)) + "y")
        } else if word.hasSuffix("ed"), word.count > 3 {
            let stem = String(word.dropLast(2))
            add(stem)
            add(String(word.dropLast(1))) // e.g., created -> create
            if hasDoubleTrailingConsonant(stem) {
                add(String(stem.dropLast()))
            }
            if stem.hasSuffix("ck") {
                add(String(stem.dropLast()))
            }
        }

        // Plurals / 3rd-person singular (-s, -es, -ies, -ves)
        if word.hasSuffix("ies"), word.count > 4 {
            add(String(word.dropLast(3)) + "y")
        } else if word.hasSuffix("ves"), word.count > 4 {
            let stem = String(word.dropLast(3))
            add(stem + "f")
            add(stem + "fe")
        } else if word.hasSuffix("es"), word.count > 3 {
            add(String(word.dropLast(2)))
            add(String(word.dropLast(1)))
        } else if word.hasSuffix("s"), !word.hasSuffix("ss"), word.count > 2 {
            add(String(word.dropLast(1)))
        }

        // Comparatives (-er, -ier) and superlatives (-est, -iest)
        if word.hasSuffix("iest"), word.count > 5 {
            add(String(word.dropLast(4)) + "y")
        } else if word.hasSuffix("est"), word.count > 4 {
            let stem = String(word.dropLast(3))
            add(stem)
            add(stem + "e")
            if hasDoubleTrailingConsonant(stem) {
                add(String(stem.dropLast()))
            }
        }

        if word.hasSuffix("ier"), word.count > 4 {
            add(String(word.dropLast(3)) + "y")
        } else if word.hasSuffix("er"), word.count > 3 {
            let stem = String(word.dropLast(2))
            add(stem)
            add(stem + "e")
            if hasDoubleTrailingConsonant(stem) {
                add(String(stem.dropLast()))
            }
        }

        // Adverbs (-ly)
        if word.hasSuffix("ily"), word.count > 4 {
            add(String(word.dropLast(3)) + "y")
        } else if word.hasSuffix("ly"), word.count > 4 {
            add(String(word.dropLast(2)))
            add(String(word.dropLast(2)) + "le")
        }

        return result
    }

    private static func hasDoubleTrailingConsonant(_ stem: String) -> Bool {
        guard stem.count >= 2 else { return false }
        let lastIndex = stem.index(before: stem.endIndex)
        let prevIndex = stem.index(before: lastIndex)
        let lastChar = stem[lastIndex]
        let prevChar = stem[prevIndex]
        let vowels: Set<Character> = ["a", "e", "i", "o", "u"]
        return lastChar == prevChar && !vowels.contains(lastChar)
    }
}
