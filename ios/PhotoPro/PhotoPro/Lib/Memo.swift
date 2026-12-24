/// Keeps the last value and what it was made from, so that a clock update or a slider move does not
/// calculate it again. The value is made in the pass that first needs it, so nothing shows without one.
@MainActor
final class Memo<Key: Equatable, Value> {
    private var last: (key: Key, value: Value)?

    func value(for key: Key, make: (Key) -> Value) -> Value {
        if let last, last.key == key { return last.value }
        let value = make(key)
        last = (key, value)
        return value
    }
}
