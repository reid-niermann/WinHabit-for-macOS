import Cocoa
import ApplicationServices

enum Direction { case left, right, up, down }

/// Windows-style snapping (Win+Arrow behaviour) for the focused window.
final class Snapper {
    enum State { case normal, left, right, max, topLeft, topRight, bottomLeft, bottomRight }

    private struct Record {
        var state: State
        var applied: CGRect      // frame the window actually ended up with
        var restore: CGRect      // frame before it was first snapped
    }
    private var records: [CGWindowID: Record] = [:]
    let assist = SnapAssist()

    // MARK: Screens (in top-left-origin global coordinates, matching accessibility)

    private func visibleFrames() -> [CGRect] {
        guard let primary = NSScreen.screens.first else { return [] }
        let h = primary.frame.maxY
        return NSScreen.screens.map { s in
            let v = s.visibleFrame
            return CGRect(x: v.minX, y: h - v.maxY, width: v.width, height: v.height)
        }
    }

    private func screen(for frame: CGRect, in screens: [CGRect]) -> CGRect? {
        screens.max { a, b in
            area(a.intersection(frame)) < area(b.intersection(frame))
        }
    }

    private func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }

    /// Without `wrap`: the nearest screen strictly to that side. With `wrap` (moving a window
    /// between monitors): falls back to cycling through every screen, so monitors stacked
    /// above or below each other are reachable too.
    private func neighbour(of s: CGRect, _ dir: Direction, in screens: [CGRect], wrap: Bool) -> CGRect? {
        let others = screens.filter { $0 != s }
        guard dir == .left || dir == .right, !others.isEmpty else { return nil }
        let beside = dir == .left
            ? others.filter { $0.midX < s.midX - 1 }.max { $0.midX < $1.midX }
            : others.filter { $0.midX > s.midX + 1 }.min { $0.midX < $1.midX }
        if let beside { return beside }
        guard wrap else { return nil }
        let ordered = screens.sorted { ($0.minX, $0.minY) < ($1.minX, $1.minY) }
        guard let i = ordered.firstIndex(of: s) else { return others.first }
        let n = ordered.count
        return ordered[(i + (dir == .left ? n - 1 : 1)) % n]
    }

    private func rect(_ state: State, on s: CGRect) -> CGRect {
        let w = (s.width / 2).rounded(), h = (s.height / 2).rounded()
        switch state {
        case .left:        return CGRect(x: s.minX, y: s.minY, width: w, height: s.height)
        case .right:       return CGRect(x: s.minX + w, y: s.minY, width: s.width - w, height: s.height)
        case .max:         return s
        case .topLeft:     return CGRect(x: s.minX, y: s.minY, width: w, height: h)
        case .topRight:    return CGRect(x: s.minX + w, y: s.minY, width: s.width - w, height: h)
        case .bottomLeft:  return CGRect(x: s.minX, y: s.minY + h, width: w, height: s.height - h)
        case .bottomRight: return CGRect(x: s.minX + w, y: s.minY + h, width: s.width - w, height: s.height - h)
        case .normal:      return s
        }
    }

    private func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 6 && abs(a.minY - b.minY) < 6 &&
        abs(a.width - b.width) < 6 && abs(a.height - b.height) < 6
    }

    // MARK: Actions

    func snap(_ dir: Direction) {
        assist.dismiss()
        guard let win = AX.focusedWindow(), let wid = AX.windowID(win),
              let frame = AX.frame(win) else { return }
        if AX.value(win, "AXFullScreen") == true { return }
        let screens = visibleFrames()
        guard let cur = screen(for: frame, in: screens) else { return }

        // A window the user has since moved or resized by hand counts as un-snapped.
        var state = State.normal
        if let r = records[wid], close(r.applied, frame) { state = r.state } else { records[wid] = nil }

        enum Action { case to(State, CGRect), restore, minimize, none }
        let action: Action
        switch (dir, state) {
        case (.left, .normal), (.left, .max):    action = .to(.left, cur)
        case (.left, .right):                    action = .restore
        case (.left, .topRight):                 action = .to(.topLeft, cur)
        case (.left, .bottomRight):              action = .to(.bottomLeft, cur)
        case (.left, .left):                     action = neighbour(of: cur, .left, in: screens, wrap: false).map { .to(.right, $0) } ?? .none
        case (.left, .topLeft):                  action = neighbour(of: cur, .left, in: screens, wrap: false).map { .to(.topRight, $0) } ?? .none
        case (.left, .bottomLeft):               action = neighbour(of: cur, .left, in: screens, wrap: false).map { .to(.bottomRight, $0) } ?? .none

        case (.right, .normal), (.right, .max):  action = .to(.right, cur)
        case (.right, .left):                    action = .restore
        case (.right, .topLeft):                 action = .to(.topRight, cur)
        case (.right, .bottomLeft):              action = .to(.bottomRight, cur)
        case (.right, .right):                   action = neighbour(of: cur, .right, in: screens, wrap: false).map { .to(.left, $0) } ?? .none
        case (.right, .topRight):                action = neighbour(of: cur, .right, in: screens, wrap: false).map { .to(.topLeft, $0) } ?? .none
        case (.right, .bottomRight):             action = neighbour(of: cur, .right, in: screens, wrap: false).map { .to(.bottomLeft, $0) } ?? .none

        case (.up, .normal):                     action = .to(.max, cur)
        case (.up, .left):                       action = .to(.topLeft, cur)
        case (.up, .right):                      action = .to(.topRight, cur)
        case (.up, .bottomLeft):                 action = .to(.left, cur)
        case (.up, .bottomRight):                action = .to(.right, cur)
        case (.up, .topLeft), (.up, .topRight):  action = .to(.max, cur)
        case (.up, .max):                        action = .none

        case (.down, .max):                      action = .restore
        case (.down, .left):                     action = .to(.bottomLeft, cur)
        case (.down, .right):                    action = .to(.bottomRight, cur)
        case (.down, .topLeft):                  action = .to(.left, cur)
        case (.down, .topRight):                 action = .to(.right, cur)
        case (.down, .normal), (.down, .bottomLeft), (.down, .bottomRight):
            action = .minimize
        }

        switch action {
        case .to(let newState, let scr):
            apply(newState, on: scr, to: win, wid: wid, from: frame, restore: records[wid]?.restore ?? frame)
            // Like Windows: with one half filled, offer the other windows for the empty half.
            if SnapAssist.enabled, newState == .left || newState == .right {
                let other: State = newState == .left ? .right : .left
                assist.show(in: rect(other, on: scr), excluding: wid) { [weak self] chosen in
                    guard let self, let f = AX.frame(chosen.element) else { return }
                    let restore = self.records[chosen.id].flatMap { self.close($0.applied, f) ? $0.restore : nil } ?? f
                    self.apply(other, on: scr, to: chosen.element, wid: chosen.id, from: f, restore: restore)
                    WindowStore.shared.noteFocused(chosen.id)
                    WindowFocus.focus(chosen)
                }
            }
        case .restore:
            let target = records[wid]?.restore ?? defaultFrame(on: cur)
            records[wid] = nil
            AX.setFrame(win, target)
        case .minimize:
            // Keep the record so un-minimizing and pressing a key continues sensibly.
            AX.setBool(win, kAXMinimizedAttribute, true)
        case .none:
            break
        }
    }

    /// Win+Shift+Left/Right: move the window to the next monitor, keeping its layout.
    func moveToScreen(_ dir: Direction) {
        assist.dismiss()
        guard let win = AX.focusedWindow(), let wid = AX.windowID(win),
              let frame = AX.frame(win) else { return }
        if AX.value(win, "AXFullScreen") == true { return }
        let screens = visibleFrames()
        guard let cur = screen(for: frame, in: screens),
              let dest = neighbour(of: cur, dir, in: screens, wrap: true) else { return }

        if let r = records[wid], close(r.applied, frame) {
            apply(r.state, on: dest, to: win, wid: wid, from: frame, restore: r.restore)
            return
        }
        records[wid] = nil
        // Same relative position and size on the destination screen.
        let w = min(frame.width, dest.width), h = min(frame.height, dest.height)
        let fx = cur.width > frame.width ? (frame.minX - cur.minX) / (cur.width - frame.width) : 0
        let fy = cur.height > frame.height ? (frame.minY - cur.minY) / (cur.height - frame.height) : 0
        let x = dest.minX + max(0, min(1, fx)) * (dest.width - w)
        let y = dest.minY + max(0, min(1, fy)) * (dest.height - h)
        let target = CGRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
        AX.setFrame(win, target)
    }

    private func apply(_ state: State, on scr: CGRect, to win: AXUIElement, wid: CGWindowID,
                       from old: CGRect, restore: CGRect) {
        AX.setFrame(win, rect(state, on: scr))
        var actual = AX.frame(win) ?? rect(state, on: scr)
        // A window that refuses to get as small as its slot would hang off the right or bottom
        // edge; slide it back so it stays on this screen.
        let x = max(scr.minX, min(actual.minX, scr.maxX - actual.width))
        let y = max(scr.minY, min(actual.minY, scr.maxY - actual.height))
        if abs(x - actual.minX) > 1 || abs(y - actual.minY) > 1 {
            AX.setPosition(win, CGPoint(x: x, y: y))
            actual = AX.frame(win) ?? actual
        }
        records[wid] = Record(state: state, applied: actual, restore: restore)
    }

    private func defaultFrame(on s: CGRect) -> CGRect {
        let w = s.width * 0.6, h = s.height * 0.7
        return CGRect(x: s.midX - w / 2, y: s.midY - h / 2, width: w, height: h)
    }
}
