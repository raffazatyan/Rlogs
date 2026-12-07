import SwiftUI
import AppKit

/// Two-pane horizontal split with a draggable divider whose position is persisted.
struct SplitPane<Left: View, Right: View>: View {
    let storageKey: String
    let minLeft: CGFloat
    let minRight: CGFloat
    let defaultLeft: CGFloat
    @ViewBuilder let left: Left
    @ViewBuilder let right: Right

    @AppStorage private var stored: Double
    @State private var dragStart: CGFloat?
    @State private var hover = false

    init(storageKey: String, minLeft: CGFloat, minRight: CGFloat, defaultLeft: CGFloat,
         @ViewBuilder left: () -> Left, @ViewBuilder right: () -> Right) {
        self.storageKey = storageKey
        self.minLeft = minLeft
        self.minRight = minRight
        self.defaultLeft = defaultLeft
        self.left = left()
        self.right = right()
        _stored = AppStorage(wrappedValue: Double(defaultLeft), storageKey)
    }

    var body: some View {
        GeometryReader { geo in
            let total = geo.size.width
            let leftW = clamp(CGFloat(stored), total)
            HStack(spacing: 0) {
                left.frame(width: leftW)
                divider(total: total, current: leftW)
                right.frame(maxWidth: .infinity)
            }
        }
    }

    private func clamp(_ w: CGFloat, _ total: CGFloat) -> CGFloat {
        let maxLeft = max(minLeft, total - minRight - 1)
        return min(max(w, minLeft), maxLeft)
    }

    private func divider(total: CGFloat, current: CGFloat) -> some View {
        Rectangle()
            .fill(hover || dragStart != nil ? DT.accent.opacity(0.6) : DT.border)
            .frame(width: 1)
            .overlay(
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .onHover { h in
                        hover = h
                        if h { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { v in
                                if dragStart == nil { dragStart = current }
                                stored = Double(clamp(dragStart! + v.translation.width, total))
                            }
                            .onEnded { _ in dragStart = nil }
                    )
            )
    }
}
