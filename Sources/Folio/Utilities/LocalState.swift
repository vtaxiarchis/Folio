import Combine
import Foundation

/// Lightweight observable box used for view-local state.
///
/// SwiftUI's `@State` is a macro whose compiler plugin ships only with full Xcode, not the
/// Command Line Tools, so the app sticks to non-macro property wrappers (`@StateObject`,
/// `@ObservedObject`, `@EnvironmentObject`, `@FocusState`) and uses this box instead.
final class LocalState<Value>: ObservableObject {
    @Published var value: Value

    init(_ value: Value) {
        self.value = value
    }
}
