/// Which way writing runs, as Unicode sees it.
public enum Direction {
    /// Whether a letter is written from right to left. Nil for anything that has no direction of its own.
    public static func isRightToLeft(_ scalar: Unicode.Scalar) -> Bool? {
        switch scalar.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF:
            scalar.properties.isAlphabetic ? true : nil
        default:
            scalar.properties.isAlphabetic ? false : nil
        }
    }

    /// Whether a paragraph runs from right to left: its first letter with a direction decides.
    public static func startsRightToLeft(_ text: some Sequence<Unicode.Scalar>) -> Bool {
        for scalar in text { if let answer = isRightToLeft(scalar) { return answer } }
        return false
    }
}
