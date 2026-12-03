import SwiftUI

/// Makes a tapped number the source of the coach sheet's zoom. iOS 18 and
/// later only; earlier systems and Reduce Motion get the standard sheet.
struct CoachZoomSource: ViewModifier {
    let id: CoachFocus
    let namespace: Namespace.ID
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *), enabled {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
        }
    }
}

/// The matching destination for `CoachZoomSource`.
struct CoachZoomDestination: ViewModifier {
    let id: CoachFocus
    let namespace: Namespace.ID
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *), enabled {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            content
        }
    }
}
