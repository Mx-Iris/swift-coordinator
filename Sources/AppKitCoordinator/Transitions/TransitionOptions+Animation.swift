#if canImport(AppKit) && !targetEnvironment(macCatalyst)

import AppKit

extension TransitionOptions {
    ///
    /// Runs `changes` inside a zero-duration `NSAnimationContext` group when
    /// `animated == false`, suppressing implicit animations triggered by AppKit.
    /// When `animated == true`, runs `changes` bare so AppKit's own defaults apply —
    /// unless `duration` or `timingFunction` asks for something else, in which case an
    /// animation group carries those overrides.
    ///
    /// This is best-effort: AppKit presentation animations that cannot be disabled
    /// (sheets, popovers, modal windows) ignore all of it.
    ///
    @MainActor
    func performWithAnimation(_ changes: () -> Void) {
        guard animated else {
            NSAnimationContext.runAnimationGroup { animationContext in
                animationContext.duration = 0
                animationContext.allowsImplicitAnimation = false
                changes()
            }
            return
        }
        guard duration != nil || timingFunction != nil else {
            changes()
            return
        }
        NSAnimationContext.runAnimationGroup { animationContext in
            applyAnimationOverrides(to: animationContext)
            changes()
        }
    }

    ///
    /// Applies the duration and timing overrides to an animation context the caller
    /// already owns, for transitions that need to run their own animation group (e.g. to
    /// hook its completion handler).
    ///
    @MainActor
    func applyAnimationOverrides(to animationContext: NSAnimationContext) {
        if let duration {
            animationContext.duration = duration
        }
        if let timingFunction {
            animationContext.timingFunction = timingFunction
        }
    }
}

#endif
