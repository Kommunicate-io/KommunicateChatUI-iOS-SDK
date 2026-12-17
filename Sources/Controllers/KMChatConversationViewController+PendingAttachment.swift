//
//  KMChatConversationViewController+PendingAttachment.swift
//  KommunicateChatUI-iOS-SDK
//

import AVFoundation
import KommunicateCore_iOS_SDK
import UIKit

enum KMChatPendingAttachment {
    case media(images: [UIImage], gifs: [String], videos: [String])
    case document(url: URL, fileName: String)
}

extension KMChatConversationViewController {
    func showPendingMedia(images: [UIImage], gifs: [String], videos: [String]) {
        let fileName = configuration.localizedStringFileName
        if let image = images.first {
            guard image.getSizeInMb() < Double(KMCoreSettings.getMaxImageSizeForUploadInMB()) else {
                showUploadRestrictionAlert()
                return
            }
            let size = Int64(image.getSizeInMb() * 1024 * 1024)
            showPendingAttachment(
                .media(images: images, gifs: gifs, videos: videos),
                thumbnail: image,
                isVideo: false,
                name: localizedString(forKey: "AttachmentPhoto", withDefaultValue: "Photo", fileName: fileName),
                meta: ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            )
        } else if let path = gifs.first ?? videos.first {
            guard isWithinUploadLimit(path: path) else {
                showUploadRestrictionAlert()
                return
            }
            let isVideo = gifs.isEmpty
            let url = URL(fileURLWithPath: path)
            let thumbnail = isVideo ? videoThumbnail(url: url) : UIImage(contentsOfFile: path)
            let name = isVideo
                ? localizedString(forKey: "AttachmentVideo", withDefaultValue: "Video", fileName: fileName)
                : url.lastPathComponent
            showPendingAttachment(
                .media(images: images, gifs: gifs, videos: videos),
                thumbnail: thumbnail,
                isVideo: isVideo,
                name: name,
                meta: fileMeta(url: url)
            )
        }
    }

    func showPendingDocument(at url: URL, fileName: String) {
        guard isWithinUploadLimit(path: url.path) else {
            showUploadRestrictionAlert()
            return
        }
        showPendingAttachment(
            .document(url: url, fileName: fileName),
            thumbnail: nil,
            isVideo: false,
            name: fileName,
            meta: fileMeta(url: url)
        )
    }

    func sendPendingAttachment(text: NSAttributedString) {
        guard let pending = pendingAttachment else { return }
        let caption = text.string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard caption.isEmpty || isMessageAllowedByProfanityFilter(caption) else { return }

        pendingAttachment = nil
        chatBar.hideAttachmentPreview()
        viewModel.sendKeyboardDoneTyping()

        switch pending {
        case let .media(images, gifs, videos):
            chatBar.clear()
            sendMediaFiles(images: images, gifs: gifs, videos: videos, caption: caption)
        case let .document(url, fileName):
            documentSelected(at: url, fileName: fileName)
            if caption.isEmpty {
                chatBar.clear()
            } else {
                chatBar.action?(.sendText(chatBar.sendButton, text))
            }
        }
    }

    private func showPendingAttachment(_ attachment: KMChatPendingAttachment, thumbnail: UIImage?, isVideo: Bool, name: String, meta: String) {
        pendingAttachment = attachment
        chatBar.showAttachmentPreview(thumbnail: thumbnail, isVideo: isVideo, name: name, meta: meta)
    }

    private func isWithinUploadLimit(path: String) -> Bool {
        guard let size = FileManager().sizeOfFile(atPath: path) else { return true }
        return size <= KMCoreSettings.getMaxImageSizeForUploadInMB() * 1024
    }

    private func fileMeta(url: URL) -> String {
        var parts: [String] = []
        if let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int64 {
            parts.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
        }
        if !url.pathExtension.isEmpty {
            parts.append(url.pathExtension.uppercased())
        }
        return parts.joined(separator: " · ")
    }

    private func videoThumbnail(url: URL) -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 200, height: 200)
        guard let image = try? generator.copyCGImage(at: .zero, actualTime: nil) else { return nil }
        return UIImage(cgImage: image)
    }
}
