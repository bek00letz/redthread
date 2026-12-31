/// What the menu says Undo and Redo will do, wherever the keyboard is.
public enum UndoWords {
    /// - Parameters:
    ///   - verb: "Undo" or "Redo".
    ///   - name: what the step is called, such as "Replace 13". Nil if there is none.
    public static func title(_ verb: String, _ name: String?) -> String {
        guard let name, !name.isEmpty else { return verb }
        return "\(verb) \(name.prefix(1).lowercased() + name.dropFirst())"
    }
}
