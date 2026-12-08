import CoreGraphics
import Foundation

/// Uses the unshifted container, so moving the existing launcher cannot feed
/// back into its next padding. Original footer and content frames stay intact.
enum GSDHanlinLauncherPlacement {
    static func bottomPadding(
        container: CGRect, footer: CGRect?, launcherSize: CGSize,
        trailingIsLeft: Bool, horizontalPadding: CGFloat,
        basePadding: CGFloat, clearance: CGFloat
    ) -> CGFloat {
        guard valid(container), let footer, valid(footer),
              launcherSize.width.isFinite, launcherSize.height.isFinite,
              launcherSize.width > 0, launcherSize.height > 0 else { return basePadding }
        let x = trailingIsLeft ? container.minX + horizontalPadding
            : container.maxX - horizontalPadding - launcherSize.width
        let original = CGRect(x: x,
            y: container.maxY - basePadding - launcherSize.height,
            width: launcherSize.width, height: launcherSize.height)
        let gap = clearance.isFinite ? max(0, clearance) : 0
        guard original.maxX > footer.minX, original.minX < footer.maxX,
              original.maxY > footer.minY - gap,
              container.intersects(footer) else { return basePadding }
        let required = max(basePadding, container.maxY - footer.minY + gap)
        let availableLift = max(0, container.height - launcherSize.height - basePadding)
        return basePadding + min(required - basePadding, availableLift)
    }


    /// Lift only on a real content collision. Each lift passes a fixed rectangle
    /// boundary, so separate obstructions need at most one pass per rectangle.
    static func bottomPaddingAvoidingContent(
        container: CGRect, contentFrames: [CGRect], launcherSize: CGSize,
        trailingIsLeft: Bool, horizontalPadding: CGFloat,
        basePadding: CGFloat, clearance: CGFloat
    ) -> CGFloat {
        guard valid(container), launcherSize.width.isFinite, launcherSize.height.isFinite,
              launcherSize.width > 0, launcherSize.height > 0,
              horizontalPadding.isFinite, basePadding.isFinite else { return basePadding }
        let frames = contentFrames.filter { valid($0) && container.intersects($0) }
        let x = trailingIsLeft ? container.minX + horizontalPadding
            : container.maxX - horizontalPadding - launcherSize.width
        let gap = clearance.isFinite ? max(0, clearance) : 0
        let maximum = max(basePadding, container.height - launcherSize.height)
        var padding = basePadding
        for _ in frames.indices {
            let candidate = CGRect(x: x, y: container.maxY - padding - launcherSize.height,
                                   width: launcherSize.width, height: launcherSize.height)
            var next = padding
            for frame in frames where candidate.maxX > frame.minX - gap
                && candidate.minX < frame.maxX + gap
                && candidate.maxY > frame.minY - gap
                && candidate.minY < frame.maxY + gap {
                next = max(next, min(maximum, container.maxY - frame.minY + gap))
            }
            guard next > padding else { break }
            padding = next
        }
        return padding
    }

    /// The original host supplies visibility and the measured unshifted extent.
    /// Content-driven launcher movement must not change scroll-content layout.
    static func scrollContentBottomMargin(
        container: CGRect, visibleLauncher: CGRect?, measuredClearance: CGFloat?
    ) -> CGFloat {
        guard valid(container), let launcher = visibleLauncher, valid(launcher),
              let extent = measuredClearance, extent.isFinite, extent > 0 else { return 0 }
        return min(container.height, extent)
    }

    private static func valid(_ frame: CGRect) -> Bool {
        !frame.isEmpty && !frame.isNull && !frame.isInfinite
            && frame.minX.isFinite && frame.minY.isFinite
            && frame.maxX.isFinite && frame.maxY.isFinite
    }
}
