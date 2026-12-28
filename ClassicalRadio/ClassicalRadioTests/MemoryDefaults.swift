import Foundation

/// Defaults that live only as long as the test. The real ones are shared by every run of the tests on the machine.
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    init() {
        // Never written to, so no file appears.
        super.init(suiteName: "ClassicalRadioTests")!
    }

    override func object(forKey defaultName: String) -> Any? {
        values[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value
    }

    override func set(_ value: Bool, forKey defaultName: String) {
        values[defaultName] = value
    }

    override func data(forKey defaultName: String) -> Data? {
        values[defaultName] as? Data
    }

    override func bool(forKey defaultName: String) -> Bool {
        values[defaultName] as? Bool ?? false
    }

    override func removeObject(forKey defaultName: String) {
        values[defaultName] = nil
    }

    override func dictionaryRepresentation() -> [String: Any] {
        values
    }
}
