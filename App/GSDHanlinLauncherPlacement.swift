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

    private static func valid(_ frame: CGRect) -> Bool {
        !frame.isEmpty && !frame.isNull && !frame.isInfinite
            && frame.minX.isFinite && frame.minY.isFinite
            && frame.maxX.isFinite && frame.maxY.isFinite
    }
}
