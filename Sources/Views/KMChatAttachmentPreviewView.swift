//
//  KMChatAttachmentPreviewView.swift
//  KommunicateChatUI-iOS-SDK
//

import RichMessageKit
import UIKit

final class KMChatAttachmentPreviewView: UIView {
    var onRemove: (() -> Void)?

    private let card = UIView()
    private let thumbnailView = UIImageView()
    private let iconView = UIImageView()
    private let playBadge = UIImageView()
    private let nameLabel = UILabel()
    private let metaLabel = UILabel()
    private let removeButton = UIButton(type: .system)
    private let borderColor = UIColor.kmDynamicColor(light: UIColor(netHex: 0xE3E1EE), dark: UIColor(netHex: 0x3A3742))

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(thumbnail: UIImage?, isVideo: Bool, name: String, meta: String, accentColor: UIColor) {
        nameLabel.text = name
        metaLabel.text = meta
        playBadge.isHidden = !isVideo || thumbnail == nil
        if let thumbnail = thumbnail {
            thumbnailView.image = thumbnail
            thumbnailView.backgroundColor = .black
            iconView.isHidden = true
        } else {
            thumbnailView.image = nil
            thumbnailView.backgroundColor = accentColor.withAlphaComponent(0.12)
            iconView.image = UIImage(systemName: isVideo ? "video.fill" : "doc.fill")
            iconView.tintColor = accentColor
            iconView.isHidden = false
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        card.layer.borderColor = borderColor.resolvedColor(with: traitCollection).cgColor
    }

    private func setupViews() {
        clipsToBounds = true

        card.backgroundColor = UIColor.kmDynamicColor(light: UIColor(netHex: 0xF4F3F8), dark: UIColor(netHex: 0x2A2830))
        card.layer.cornerRadius = 12
        card.layer.borderWidth = 1
        card.layer.borderColor = borderColor.resolvedColor(with: traitCollection).cgColor

        thumbnailView.contentMode = .scaleAspectFill
        thumbnailView.clipsToBounds = true
        thumbnailView.layer.cornerRadius = 8

        iconView.contentMode = .scaleAspectFit
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)

        playBadge.image = UIImage(systemName: "play.circle.fill")
        playBadge.tintColor = .white
        playBadge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        playBadge.layer.shadowColor = UIColor.black.cgColor
        playBadge.layer.shadowOpacity = 0.4
        playBadge.layer.shadowRadius = 2
        playBadge.layer.shadowOffset = .zero

        nameLabel.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        nameLabel.textColor = UIColor.kmDynamicColor(light: UIColor(netHex: 0x1B2321), dark: UIColor(netHex: 0xECEAF1))
        nameLabel.lineBreakMode = .byTruncatingMiddle

        metaLabel.font = UIFont.systemFont(ofSize: 11)
        metaLabel.textColor = UIColor.kmDynamicColor(light: UIColor(netHex: 0x6B7280), dark: UIColor(netHex: 0x9C98A6))

        let symbol = UIImage.SymbolConfiguration(pointSize: 9, weight: .bold)
        removeButton.setImage(UIImage(systemName: "xmark", withConfiguration: symbol), for: .normal)
        removeButton.tintColor = UIColor.kmDynamicColor(light: UIColor(netHex: 0x4B5563), dark: UIColor(netHex: 0xD6D3DE))
        removeButton.backgroundColor = UIColor.kmDynamicColor(light: UIColor(netHex: 0xE4E2EC), dark: UIColor(netHex: 0x3A3742))
        removeButton.layer.cornerRadius = 11
        removeButton.accessibilityLabel = SystemMessage.ButtonName.Remove
        removeButton.addTarget(self, action: #selector(removeTapped), for: .touchUpInside)

        let labels = UIStackView(arrangedSubviews: [nameLabel, metaLabel])
        labels.axis = .vertical
        labels.spacing = 2

        addViewsForAutolayout(views: [card])
        card.addViewsForAutolayout(views: [thumbnailView, labels, removeButton])
        thumbnailView.addViewsForAutolayout(views: [iconView, playBadge])

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            card.heightAnchor.constraint(equalToConstant: 50),

            thumbnailView.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 7),
            thumbnailView.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            thumbnailView.widthAnchor.constraint(equalToConstant: 36),
            thumbnailView.heightAnchor.constraint(equalToConstant: 36),

            iconView.centerXAnchor.constraint(equalTo: thumbnailView.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: thumbnailView.centerYAnchor),
            playBadge.centerXAnchor.constraint(equalTo: thumbnailView.centerXAnchor),
            playBadge.centerYAnchor.constraint(equalTo: thumbnailView.centerYAnchor),

            labels.leadingAnchor.constraint(equalTo: thumbnailView.trailingAnchor, constant: 10),
            labels.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            labels.trailingAnchor.constraint(equalTo: removeButton.leadingAnchor, constant: -10),

            removeButton.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
            removeButton.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            removeButton.widthAnchor.constraint(equalToConstant: 22),
            removeButton.heightAnchor.constraint(equalToConstant: 22)
        ])
    }

    @objc private func removeTapped() {
        onRemove?()
    }
}
