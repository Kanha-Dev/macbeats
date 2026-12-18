import Foundation

#if os(iOS) && canImport(ActivityKit)
import ActivityKit

/// This file and MobileActivitySnapshot.swift belong to BOTH the iOS app and
/// its WidgetKit extension. No separate copy of the attributes type is allowed.
struct MacBeatsActivityAttributes: ActivityAttributes {
    typealias ContentState = MobileActivityPresentation

    var sessionID: String
}
#endif
