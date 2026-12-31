import SwiftUI

/// The macOS 27 SDK exposes `@State` as a macro whose compiler plugin ships only with Xcode.
/// Referring to the property wrapper type through an alias lets the project build with the
/// Command Line Tools alone.
typealias ViewState<Value> = SwiftUI.State<Value>
