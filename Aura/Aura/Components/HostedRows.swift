import SwiftUI
import UIKit

/// Moves a `HostedRows` list from outside it: the letter rail's jumps.
final class HostedRowsScroller {
    fileprivate weak var view: UICollectionView?

    func scroll(toRow row: Int) {
        guard let view, row < view.numberOfItems(inSection: 1) else { return }
        view.scrollToItem(at: IndexPath(item: row, section: 1), at: .top, animated: false)
    }

    func scrollToTop() {
        guard let view else { return }
        view.setContentOffset(CGPoint(x: 0, y: -view.adjustedContentInset.top), animated: false)
    }
}

/// A very long list drawn by UIKit, its rows still SwiftUI views (swipes and menus included).
/// SwiftUI's `List` built all 22 000 rows of Songs on every sort, freezing it for seconds; a
/// collection view only ever builds the rows on screen, as Amperfy and the Music app do.
struct HostedRows<Header: View, Row: View, Footer: View>: UIViewRepresentable {
    let count: Int
    /// Changes when the rows change as a whole (a new sort or filter): everything reloads.
    let version: Int
    let scroller: HostedRowsScroller
    @ViewBuilder let header: () -> Header
    let row: (Int) -> Row
    @ViewBuilder let footer: () -> Footer
    var onShow: (Int) -> Void = { _ in }
    var onHide: (Int) -> Void = { _ in }
    /// Pull to refresh, on the list itself. Not `.refreshable`: handed down to the rows, it
    /// made the chips' own little scroll view pull to refresh as well.
    var onRefresh: (@MainActor () async -> Void)?
    /// A cover page: the head runs under the bar and the status bar, as the other cover
    /// pages do, instead of starting below them.
    var edgeToEdge = false
    /// What floats over the foot of the page (mini player, download card), kept clear.
    var footRoom: CGFloat = 0
    /// How far the rows have scrolled, for a cover page's stretch and bar title.
    var onScroll: ((CGFloat) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UICollectionView {
        var config = UICollectionLayoutListConfiguration(appearance: .plain)
        config.backgroundColor = .clear
        // Lines between songs only, never under the page's head or foot.
        config.itemSeparatorHandler = { path, separator in
            var separator = separator
            separator.topSeparatorVisibility = .hidden
            if path.section != 1 { separator.bottomSeparatorVisibility = .hidden }
            return separator
        }
        let view = UICollectionView(frame: .zero, collectionViewLayout: UICollectionViewCompositionalLayout.list(using: config))
        view.backgroundColor = .clear
        view.showsVerticalScrollIndicator = false
        view.allowsSelection = false
        view.register(HostedRowCell.self, forCellWithReuseIdentifier: "row")
        if edgeToEdge {
            view.contentInsetAdjustmentBehavior = .never
            // As the other cover pages: the bar's own veil drew a hard band over the page.
            if #available(iOS 26, *) { view.topEdgeEffect.isHidden = true }
            // The cover runs on under the iPhone Duo's column of bars, past the list's own side.
            view.clipsToBounds = false
        }
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        context.coordinator.parent = self
        if onRefresh != nil {
            let control = UIRefreshControl()
            control.addTarget(context.coordinator, action: #selector(Coordinator.refresh(_:)), for: .valueChanged)
            view.refreshControl = control
        }
        scroller.view = view
        return view
    }

    func updateUIView(_ view: UICollectionView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        scroller.view = view
        if view.contentInset.bottom != footRoom {
            // A page read to its end stays at its end when a card comes up over it.
            let end = view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom
            let follows = footRoom > view.contentInset.bottom && end > 0 && view.contentOffset.y >= end - 24
            let grown = footRoom - view.contentInset.bottom
            view.contentInset.bottom = footRoom
            if follows { view.setContentOffset(CGPoint(x: 0, y: end + grown), animated: true) }
        }
        if coordinator.version != version || coordinator.count != count {
            coordinator.version = version
            coordinator.count = count
            view.reloadData()
        } else {
            // The page's state changed (a chip, the playing song): redraw what's on screen.
            view.reconfigureItems(at: view.indexPathsForVisibleItems)
        }
    }

    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            parent.onScroll?(scrollView.contentOffset.y + scrollView.adjustedContentInset.top)
        }

        var parent: HostedRows!
        var version = Int.min
        var count = 0

        func numberOfSections(in collectionView: UICollectionView) -> Int { 3 }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            section == 1 ? count : 1
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "row", for: path)
            // The rows get none of the page's environment: what they need, the page hands them.
            switch path.section {
            case 0:
                cell.contentConfiguration = UIHostingConfiguration { parent.header() }.margins(.all, 0)
            case 1:
                let index = path.item
                cell.contentConfiguration = UIHostingConfiguration { parent.row(index) }.margins(.all, 0)
            default:
                cell.contentConfiguration = UIHostingConfiguration { parent.footer() }.margins(.all, 0)
            }
            cell.backgroundConfiguration = .clear()
            return cell
        }

        @objc func refresh(_ control: UIRefreshControl) {
            Task { @MainActor in
                await parent.onRefresh?()
                control.endRefreshing()
            }
        }

        func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell,
                            forItemAt path: IndexPath) {
            if path.section == 1 { parent.onShow(path.item) }
        }

        func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell,
                            forItemAt path: IndexPath) {
            if path.section == 1 { parent.onHide(path.item) }
        }
    }
}

/// A cell under the bar pushed its content down by the bar's height and grew by as much: a
/// cover page's cover started below the buttons, with a gap before the first song.
private final class HostedRowCell: UICollectionViewListCell {
    override var safeAreaInsets: UIEdgeInsets { .zero }
}
