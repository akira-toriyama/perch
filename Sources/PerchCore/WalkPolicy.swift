import CoreGraphics

/// What one enumeration keeps of the AX tree. The modes share the walker, and
/// only this differs.
public struct WalkPolicy: Sendable, Equatable {
    /// Roles to accept outside an `AXWebArea`.
    public let nativeRoles: Set<String>
    /// Roles to accept inside one.
    public let webRoles: Set<String>
    /// The smallest frame to accept. The two are apart because regional mode
    /// asks for a landscape shape: articles are wide, and not always tall.
    public let minWidth: CGFloat
    public let minHeight: CGFloat
    /// Whether an element must advertise a press or a context menu. Regional
    /// mode does not ask: its picks are copied or focused, and most containers
    /// cannot be pressed.
    public let requirePress: Bool

    /// Hint mode over `bundleID`, whose `[behavior."<bundle>"]` overrides win.
    /// They have no web roles, so `[behavior.web].roles` holds in every app.
    public static func hints(_ behavior: BehaviorConfig, for bundleID: String) -> WalkPolicy {
        let size = CGFloat(behavior.effectiveMinSize(for: bundleID))
        return WalkPolicy(
            nativeRoles: Set(behavior.effectiveRoles(for: bundleID)),
            webRoles: Set(behavior.effectiveWebRoles),
            minWidth: size,
            minHeight: size,
            requirePress: true)
    }

    /// Regional mode.
    public static func regions(_ regional: RegionalConfig) -> WalkPolicy {
        WalkPolicy(
            nativeRoles: AXRoles.regionalRoles,
            webRoles: AXRoles.regionalRoles,
            minWidth: CGFloat(regional.minWidth),
            minHeight: CGFloat(regional.minHeight),
            requirePress: false)
    }

    /// An element without a role has the empty one, which an empty string in a
    /// list of the config does not name.
    public func accepts(role: String, inWebArea: Bool) -> Bool {
        !role.isEmpty && (inWebArea ? webRoles : nativeRoles).contains(role)
    }
}
