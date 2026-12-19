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

// Each Spotify class is optional and can change independently. These run
// even when Eevee's glass player theme is disabled.
struct EACArtworkGroup: HookGroup {}
struct EACCarouselGroup: HookGroup {}
struct EACHeaderGroup: HookGroup {}
struct EACInfoGroup: HookGroup {}

class EACArtworkHook: ClassHook<UIView> {
    typealias Group = EACArtworkGroup
    static let targetName = "_TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView"

    func didMoveToWindow() {
        orig.didMoveToWindow()
        EACPlayerLayout(target)
    }

    func layoutSubviews() {
        orig.layoutSubviews()
        EACPlayerLayout(target)
    }
}

class EACCarouselHook: ClassHook<UICollectionView> {
    typealias Group = EACCarouselGroup
    static let targetName = "_TtC35NowPlaying_ContentLayerPlatformImpl24AccessibleCollectionView"

    func layoutSubviews() {
        orig.layoutSubviews()
        EACPlayerLayout(target)
    }
}

class EACHeaderHook: ClassHook<UIViewController> {
    typealias Group = EACHeaderGroup
    static let targetName = "_TtC20NowPlaying_ModesImpl18HeaderElementsUnit"

    func viewDidLayoutSubviews() {
        orig.viewDidLayoutSubviews()
        if let header = target.viewIfLoaded { EACPlayerLayout(header) }
    }
}

class EACInfoHook: ClassHook<UIViewController> {
    typealias Group = EACInfoGroup
    static let targetName = "_TtC20NowPlaying_ModesImpl23InformationElementsUnit"

    func viewDidLayoutSubviews() {
        orig.viewDidLayoutSubviews()
        if let info = target.viewIfLoaded { EACPlayerLayout(info) }
    }
}

func activateEACPlayer() {
    if NSClassFromString(EACArtworkHook.targetName) != nil { EACArtworkGroup().activate() }
    if NSClassFromString(EACCarouselHook.targetName) != nil { EACCarouselGroup().activate() }
    if NSClassFromString(EACHeaderHook.targetName) != nil { EACHeaderGroup().activate() }
    if NSClassFromString(EACInfoHook.targetName) != nil { EACInfoGroup().activate() }
}
