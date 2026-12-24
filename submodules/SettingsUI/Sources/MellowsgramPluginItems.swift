import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI

private class MellowsgramPluginBlockNode: ListViewItemNode {
    private let backgroundNode = ASDisplayNode()
    private let topStripeNode = ASDisplayNode()
    private let bottomStripeNode = ASDisplayNode()
    private let maskNode = ASImageNode()

    init() {
        super.init(layerBacked: false)
        self.backgroundNode.isLayerBacked = true
        self.topStripeNode.isLayerBacked = true
        self.bottomStripeNode.isLayerBacked = true
        self.addSubnode(self.backgroundNode)
        self.addSubnode(self.topStripeNode)
        self.addSubnode(self.bottomStripeNode)
        self.addSubnode(self.maskNode)
    }

    func updateBlock(theme: PresentationTheme, params: ListViewItemLayoutParams, neighbors: ItemListNeighbors, height: CGFloat, insets: UIEdgeInsets) {
        let separatorHeight = UIScreenPixel
        let hasCorners = itemListHasRoundedBlockLayout(params)
        let topCorners: Bool
        switch neighbors.top {
        case .sameSection(false):
            topCorners = false
            self.topStripeNode.isHidden = true
        default:
            topCorners = true
            self.topStripeNode.isHidden = hasCorners
        }
        let bottomCorners: Bool
        switch neighbors.bottom {
        case .sameSection(false):
            bottomCorners = false
            self.bottomStripeNode.isHidden = false
        default:
            bottomCorners = true
            self.bottomStripeNode.isHidden = hasCorners
        }
        self.backgroundNode.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.topStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor
        self.bottomStripeNode.backgroundColor = theme.list.itemBlocksSeparatorColor
        self.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(theme, top: topCorners, bottom: bottomCorners, glass: true) : nil
        self.backgroundNode.frame = CGRect(x: 0, y: -min(insets.top, separatorHeight), width: params.width, height: height + min(insets.top, separatorHeight) + min(insets.bottom, separatorHeight))
        self.maskNode.frame = self.backgroundNode.frame.inset(by: UIEdgeInsets(top: 0, left: params.leftInset, bottom: 0, right: params.rightInset))
        self.topStripeNode.frame = CGRect(x: 0, y: -min(insets.top, separatorHeight), width: params.width, height: separatorHeight)
        let separatorInset: CGFloat
        switch neighbors.bottom {
        case .sameSection(false): separatorInset = params.leftInset + 16
        default: separatorInset = 0
        }
        self.bottomStripeNode.frame = CGRect(x: separatorInset, y: height - separatorHeight, width: params.width - separatorInset, height: separatorHeight)
    }
}

final class MellowsgramPluginRowItem: ListViewItem, ItemListItem {
    let theme: PresentationTheme
    let id: String
    let name: String
    let detail: String
    let enabled: Bool
    let hasSettings: Bool
    let sectionId: ItemListSectionId
    let toggle: (Bool) -> Void
    let openSettings: () -> Void
    let openInfo: () -> Void

    init(theme: PresentationTheme, id: String, name: String, detail: String, enabled: Bool, hasSettings: Bool, sectionId: ItemListSectionId, toggle: @escaping (Bool) -> Void, openSettings: @escaping () -> Void, openInfo: @escaping () -> Void) {
        self.theme = theme
        self.id = id
        self.name = name
        self.detail = detail
        self.enabled = enabled
        self.hasSettings = hasSettings
        self.sectionId = sectionId
        self.toggle = toggle
        self.openSettings = openSettings
        self.openInfo = openInfo
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = MellowsgramPluginRowNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? MellowsgramPluginRowNode else { return }
            let makeLayout = node.asyncLayout()
            async {
                let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                Queue.mainQueue().async { completion(layout, { _ in apply() }) }
            }
        }
    }
}

private final class MellowsgramPluginRowNode: MellowsgramPluginBlockNode {
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let enabledSwitch = UISwitch()
    private let settingsButton = UIButton(type: .system)
    private let infoButton = UIButton(type: .system)
    private var item: MellowsgramPluginRowItem?

    override func didLoad() {
        super.didLoad()
        self.titleLabel.font = .systemFont(ofSize: 16, weight: .medium)
        self.titleLabel.lineBreakMode = .byTruncatingTail
        self.detailLabel.font = .systemFont(ofSize: 12)
        self.detailLabel.lineBreakMode = .byTruncatingTail
        self.settingsButton.setImage(UIImage(systemName: "gearshape"), for: .normal)
        self.infoButton.setImage(UIImage(systemName: "info.circle"), for: .normal)
        self.settingsButton.addTarget(self, action: #selector(self.settingsPressed), for: .touchUpInside)
        self.infoButton.addTarget(self, action: #selector(self.infoPressed), for: .touchUpInside)
        self.enabledSwitch.addTarget(self, action: #selector(self.enabledChanged), for: .valueChanged)
        let controls: [UIView] = [self.titleLabel, self.detailLabel, self.settingsButton, self.infoButton, self.enabledSwitch]
        for control in controls {
            self.view.addSubview(control)
        }
    }

    func asyncLayout() -> (_ item: MellowsgramPluginRowItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            let height: CGFloat = 72
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height), insets: insets)
            return (layout, { [weak self] in
                guard let self else { return }
                self.item = item
                self.updateBlock(theme: item.theme, params: params, neighbors: neighbors, height: height, insets: insets)
                let right = params.width - params.rightInset - 16
                let switchX = right - 51
                let settingsX = switchX - 44
                let infoX = (item.hasSettings ? settingsX : switchX) - 44
                let left = params.leftInset + 16
                let textWidth = max(60, infoX - left - 8)
                self.titleLabel.text = item.name
                self.titleLabel.textColor = item.theme.list.itemPrimaryTextColor
                self.titleLabel.frame = CGRect(x: left, y: 13, width: textWidth, height: 23)
                self.detailLabel.text = item.detail
                self.detailLabel.textColor = item.theme.list.itemSecondaryTextColor
                self.detailLabel.frame = CGRect(x: left, y: 39, width: textWidth, height: 18)
                self.enabledSwitch.onTintColor = item.theme.list.itemAccentColor
                self.enabledSwitch.setOn(item.enabled, animated: false)
                self.enabledSwitch.frame = CGRect(x: switchX, y: 20, width: 51, height: 31)
                self.enabledSwitch.accessibilityLabel = item.name
                self.settingsButton.tintColor = item.theme.list.itemAccentColor
                self.settingsButton.frame = CGRect(x: settingsX, y: 14, width: 44, height: 44)
                self.settingsButton.isHidden = !item.hasSettings
                self.settingsButton.accessibilityLabel = "Settings: \(item.name)"
                self.infoButton.tintColor = item.theme.list.itemAccentColor
                self.infoButton.frame = CGRect(x: infoX, y: 14, width: 44, height: 44)
                self.infoButton.accessibilityLabel = "Information: \(item.name)"
            })
        }
    }

    @objc private func enabledChanged() { self.item?.toggle(self.enabledSwitch.isOn) }
    @objc private func settingsPressed() { self.item?.openSettings() }
    @objc private func infoPressed() { self.item?.openInfo() }
}

final class MellowsgramPluginSliderItem: ListViewItem, ItemListItem {
    let theme: PresentationTheme
    let title: String
    let min: Double
    let max: Double
    let step: Double
    let value: Double
    let sectionId: ItemListSectionId
    let updated: (Double) -> Void

    init(theme: PresentationTheme, title: String, min: Double, max: Double, step: Double, value: Double, sectionId: ItemListSectionId, updated: @escaping (Double) -> Void) {
        self.theme = theme
        self.title = title
        self.min = min
        self.max = max
        self.step = step
        self.value = value
        self.sectionId = sectionId
        self.updated = updated
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = MellowsgramPluginSliderNode()
            let (layout, apply) = node.asyncLayout()(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? MellowsgramPluginSliderNode else { return }
            let makeLayout = node.asyncLayout()
            async {
                let (layout, apply) = makeLayout(self, params, itemListNeighbors(item: self, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self)))
                Queue.mainQueue().async { completion(layout, { _ in apply() }) }
            }
        }
    }
}

private final class MellowsgramPluginSliderNode: MellowsgramPluginBlockNode {
    private let titleLabel = UILabel()
    private let valueLabel = UILabel()
    private let slider = UISlider()
    private var item: MellowsgramPluginSliderItem?

    override func didLoad() {
        super.didLoad()
        self.titleLabel.font = .systemFont(ofSize: 16)
        self.valueLabel.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
        self.valueLabel.textAlignment = .right
        self.slider.isContinuous = false
        self.slider.addTarget(self, action: #selector(self.sliderChanged), for: .valueChanged)
        let controls: [UIView] = [self.titleLabel, self.valueLabel, self.slider]
        for control in controls { self.view.addSubview(control) }
    }

    func asyncLayout() -> (_ item: MellowsgramPluginSliderItem, _ params: ListViewItemLayoutParams, _ neighbors: ItemListNeighbors) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params, neighbors in
            let height: CGFloat = 88
            let insets = itemListNeighborsGroupedInsets(neighbors, params)
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height), insets: insets)
            return (layout, { [weak self] in
                guard let self else { return }
                self.item = item
                self.updateBlock(theme: item.theme, params: params, neighbors: neighbors, height: height, insets: insets)
                let left = params.leftInset + 16
                let width = params.width - params.leftInset - params.rightInset - 32
                self.titleLabel.text = item.title
                self.titleLabel.textColor = item.theme.list.itemPrimaryTextColor
                self.titleLabel.frame = CGRect(x: left, y: 10, width: max(40, width - 80), height: 24)
                self.valueLabel.text = String(format: "%g", item.value)
                self.valueLabel.textColor = item.theme.list.itemSecondaryTextColor
                self.valueLabel.frame = CGRect(x: left + width - 80, y: 10, width: 80, height: 24)
                self.slider.minimumValue = Float(item.min)
                self.slider.maximumValue = Float(item.max)
                self.slider.minimumTrackTintColor = item.theme.list.itemAccentColor
                if !self.slider.isTracking { self.slider.value = Float(item.value) }
                self.slider.frame = CGRect(x: left, y: 39, width: width, height: 36)
                self.slider.accessibilityLabel = item.title
                self.slider.accessibilityValue = self.valueLabel.text
            })
        }
    }

    @objc private func sliderChanged() {
        guard let item = self.item else { return }
        let snapped = min(item.max, max(item.min, item.min + ((Double(self.slider.value) - item.min) / item.step).rounded() * item.step))
        self.valueLabel.text = String(format: "%g", snapped)
        self.slider.accessibilityValue = self.valueLabel.text
        item.updated(snapped)
    }
}
