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
        EACRowLayout(target)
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
        EACRowLayout(target)
    }

    func layoutSubviews() {
        orig.layoutSubviews()
        EACRowLayout(target)
    }
}

// Only report attachment. Eevee and Spotify already drive layout of the
// artwork and carousel. Never reparent controls inside their layout passes.
struct EACArtworkGroup: HookGroup {}

class EACArtworkHook: ClassHook<UIView> {
    typealias Group = EACArtworkGroup
    static let targetName = "_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView"

    func didMoveToWindow() {
        orig.didMoveToWindow()
        EACArtworkMoved(target)
    }
}

func activateEACPlayer() {
    if NSClassFromString(EACArtworkHook.targetName) != nil { EACArtworkGroup().activate() }
}
