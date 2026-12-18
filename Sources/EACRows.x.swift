import EACBridge
import Orion
import UIKit

struct EACRowsGroup: HookGroup {}

// UIKit can recycle a cell several times while the main run loop is tracking
// a finger. Invalidate before reuse and read the new content after layout.
class EACCollectionRow: ClassHook<UICollectionViewCell> {
    typealias Group = EACRowsGroup

    func prepareForReuse() {
        EACRowWillReuse(target)
        orig.prepareForReuse()
    }

    func didMoveToWindow() {
        orig.didMoveToWindow()
        if target.window != nil { EACRowLayout(target) }
    }

    func layoutSubviews() {
        orig.layoutSubviews()
        EACRowLayout(target)
    }
}

class EACTableRow: ClassHook<UITableViewCell> {
    typealias Group = EACRowsGroup

    func prepareForReuse() {
        EACRowWillReuse(target)
        orig.prepareForReuse()
    }

    func didMoveToWindow() {
        orig.didMoveToWindow()
        if target.window != nil { EACRowLayout(target) }
    }

    func layoutSubviews() {
        orig.layoutSubviews()
        EACRowLayout(target)
    }
}
