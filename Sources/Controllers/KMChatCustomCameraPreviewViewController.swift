//
//  KMChatCustomCameraPreviewViewController.swift
//  KommunicateChatUI-iOS-SDK
//
//  Created by Mukesh Thawani on 04/05/17.
//

import UIKit

// swiftlint:disable:next type_name
final class KMChatCustomCameraPreviewViewController: KMChatBaseViewController, Localizable {
    // MARK: - Variables and Types

    weak var customCamDelegate: KMChatCustomCameraProtocol?
    var image: UIImage!
    var allowsCaption = false

    private let maxCaptionHeight: CGFloat = 120
    private let captionBar = UIView()
    private let captionTextView = UITextView()
    private let captionPlaceholder = UILabel()
    private let sendButton = UIButton(type: .custom)
    private var captionBarBottomConstraint: NSLayoutConstraint!
    private var captionHeightConstraint: NSLayoutConstraint!

    @IBOutlet fileprivate var scrollView: UIScrollView!
    @IBOutlet fileprivate var imageView: UIImageView!

    @IBOutlet private var imageViewTopConstraint: NSLayoutConstraint!
    @IBOutlet private var imageViewBottomConstraint: NSLayoutConstraint!
    @IBOutlet private var imageViewLeadingConstraint: NSLayoutConstraint!
    @IBOutlet private var imageViewTrailingConstraint: NSLayoutConstraint!

    // MARK: - Lifecycle

    static func instance(with image: UIImage) -> KMChatCustomCameraPreviewViewController {
        let viewController: KMChatCustomCameraPreviewViewController = UIStoryboard(storyboard: .camera).instantiateViewController()
        viewController.image = image

        return viewController
    }

    required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
    }

    public required init(configuration: KMChatConfiguration) {
        super.init(configuration: configuration)
    }

    override func loadView() {
        super.loadView()
        validateEnvironment()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupContent()
        setupFloatingButtons()
        setupCaptionBar()
        title = localizedString(forKey: "SendPhoto", withDefaultValue: SystemMessage.LabelName.SendPhoto, fileName: configuration.localizedStringFileName)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        updateMinZoomScaleForSize(size: view.bounds.size)
        updateConstraintsForSize(size: view.bounds.size)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChange(_:)),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateCaptionFieldBorder()
    }

    // MARK: - Method of class

    private func validateEnvironment() {
        guard image != nil else {
            fatalError("Please use instance(_:) or set image")
        }
    }

    private func setupContent() {
        imageView.image = image
        imageView.sizeToFit()

        scrollView.delegate = self

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(tap:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
    }

    private func updateMinZoomScaleForSize(size: CGSize) {
        let widthScale = size.width / imageView.bounds.width
        let heightScale = size.height / imageView.bounds.height
        let minScale = min(widthScale, heightScale)

        scrollView.minimumZoomScale = minScale
        scrollView.zoomScale = minScale
    }

    private func updateConstraintsXY(xOffset: CGFloat, yOffset: CGFloat) {
        imageViewTopConstraint?.constant = yOffset
        imageViewBottomConstraint?.constant = yOffset

        imageViewLeadingConstraint?.constant = xOffset
        imageViewTrailingConstraint?.constant = xOffset
    }

    fileprivate func updateConstraintsForSize(size: CGSize) {
        let yOffset = max(0, (size.height - imageView.frame.height) / 2)
        let xOffset = max(0, (size.width - imageView.frame.width) / 2)

        updateConstraintsXY(xOffset: xOffset, yOffset: yOffset)
    }

    @objc private func doubleTapped(tap: UITapGestureRecognizer) {
        UIView.animate(withDuration: 0.5, animations: { [weak self, weak imageView] in
            guard let self = self else { return }
            guard let imageView = imageView else { return }

            let view = imageView

            let viewFrame = view.frame

            let location = tap.location(in: view)
            let viewWidth = viewFrame.size.width / 2.0
            let viewHeight = viewFrame.size.height / 2.0

            let rect = CGRect(
                x: location.x - (viewWidth / 2),
                y: location.y - (viewHeight / 2),
                width: viewWidth,
                height: viewHeight
            )

            if self.scrollView.minimumZoomScale == self.scrollView.zoomScale {
                self.scrollView.zoom(to: rect, animated: false)
            } else {
                self.updateMinZoomScaleForSize(size: self.view.bounds.size)
            }

        }, completion: nil)
    }

    func setSelectedImage(pickImage: UIImage, camDelegate: KMChatCustomCameraProtocol?) {
        image = pickImage
        customCamDelegate = camDelegate
    }

    @objc private func sendPhotoPress() {
        let caption = allowsCaption ? captionTextView.text.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let delegate = customCamDelegate
        let photo = image!
        view.endEditing(true)
        navigationController?.dismiss(animated: true, completion: {
            delegate?.customCameraDidTakePicture(cropedImage: photo, caption: caption)
        })
    }

    @IBAction private func close(_: Any) {
        _ = navigationController?.popViewController(animated: true)
    }

    @objc private func cancelPress() {
        view.endEditing(true)
        navigationController?.dismiss(animated: true, completion: nil)
    }


    private var accentColor: UIColor {
        configuration.chatBar.sendButtonTintColor ?? KMChatAppSettingsUserDefaults().getAttachmentIconsTintColor()
    }

    private func setupFloatingButtons() {
        let cancelButton = makeRoundButton(systemImage: "xmark", label: SystemMessage.ButtonName.Cancel)
        cancelButton.addTarget(self, action: #selector(cancelPress), for: .touchUpInside)
        let retakeButton = makeRoundButton(systemImage: "arrow.counterclockwise", label: SystemMessage.LabelName.Camera)
        retakeButton.addTarget(self, action: #selector(close(_:)), for: .touchUpInside)

        view.addViewsForAutolayout(views: [cancelButton, retakeButton])
        NSLayoutConstraint.activate([
            cancelButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            cancelButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            retakeButton.topAnchor.constraint(equalTo: cancelButton.topAnchor),
            retakeButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16)
        ])
    }

    private func makeRoundButton(systemImage: String, label: String) -> UIButton {
        let button = UIButton(type: .system)
        let symbol = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        button.setImage(UIImage(systemName: systemImage, withConfiguration: symbol), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        button.layer.cornerRadius = 20
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.15).cgColor
        button.accessibilityLabel = label
        button.widthAnchor.constraint(equalToConstant: 40).isActive = true
        button.heightAnchor.constraint(equalToConstant: 40).isActive = true
        return button
    }

    private func setupCaptionBar() {
        captionBar.backgroundColor = UIColor.kmDynamicColor(light: .white, dark: UIColor(netHex: 0x1F1D24))
        captionBar.layer.cornerRadius = 24
        captionBar.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        captionBar.layer.shadowColor = UIColor.black.cgColor
        captionBar.layer.shadowOpacity = 0.15
        captionBar.layer.shadowRadius = 8
        captionBar.layer.shadowOffset = CGSize(width: 0, height: -2)
        if !UIColor.isKMDarkModeEnabled {
            captionBar.overrideUserInterfaceStyle = .light
        }

        captionTextView.font = UIFont.systemFont(ofSize: 16)
        captionTextView.textColor = UIColor.kmDynamicColor(light: UIColor(netHex: 0x1B2321), dark: UIColor(netHex: 0xECEAF1))
        captionTextView.backgroundColor = UIColor.kmDynamicColor(light: UIColor(netHex: 0xF2F1F7), dark: UIColor(netHex: 0x2C2A33))
        captionTextView.tintColor = accentColor
        captionTextView.layer.cornerRadius = 22
        captionTextView.textContainerInset = UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        captionTextView.isScrollEnabled = false
        captionTextView.delegate = self
        captionTextView.isHidden = !allowsCaption

        captionPlaceholder.text = localizedString(forKey: "ChatHere", withDefaultValue: SystemMessage.Information.ChatHere, fileName: configuration.localizedStringFileName)
        captionPlaceholder.font = captionTextView.font
        captionPlaceholder.textColor = UIColor.kmDynamicColor(light: UIColor(netHex: 0x8A94A6), dark: UIColor(netHex: 0x8E8A99))
        captionTextView.addViewsForAutolayout(views: [captionPlaceholder])

        var sendImage = UIImage(named: "icon_send_white", in: Bundle.km, compatibleWith: nil)
        sendImage = sendImage?.imageFlippedForRightToLeftLayoutDirection()
        sendButton.setImage(sendImage, for: .normal)
        sendButton.imageEdgeInsets = UIEdgeInsets(top: 11, left: 11, bottom: 11, right: 11)
        sendButton.backgroundColor = accentColor
        sendButton.layer.cornerRadius = 22
        sendButton.accessibilityLabel = SystemMessage.LabelName.SendPhoto
        sendButton.addTarget(self, action: #selector(sendPhotoPress), for: .touchUpInside)

        view.addViewsForAutolayout(views: [captionBar])
        captionBar.addViewsForAutolayout(views: [captionTextView, sendButton])

        captionBarBottomConstraint = captionBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        captionHeightConstraint = captionTextView.heightAnchor.constraint(lessThanOrEqualToConstant: maxCaptionHeight)
        NSLayoutConstraint.activate([
            captionBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            captionBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            captionBarBottomConstraint,

            captionTextView.topAnchor.constraint(equalTo: captionBar.topAnchor, constant: 16),
            captionTextView.leadingAnchor.constraint(equalTo: captionBar.leadingAnchor, constant: 16),
            captionTextView.trailingAnchor.constraint(equalTo: sendButton.leadingAnchor, constant: -10),
            captionTextView.bottomAnchor.constraint(equalTo: captionBar.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            captionTextView.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            captionHeightConstraint,

            captionPlaceholder.leadingAnchor.constraint(equalTo: captionTextView.leadingAnchor, constant: 19),
            captionPlaceholder.topAnchor.constraint(equalTo: captionTextView.topAnchor, constant: 12),

            sendButton.trailingAnchor.constraint(equalTo: captionBar.trailingAnchor, constant: -16),
            sendButton.bottomAnchor.constraint(equalTo: captionTextView.bottomAnchor),
            sendButton.widthAnchor.constraint(equalToConstant: 44),
            sendButton.heightAnchor.constraint(equalToConstant: 44)
        ])
        if !allowsCaption {
            captionTextView.leadingAnchor.constraint(equalTo: sendButton.leadingAnchor).isActive = true
        }
        updateCaptionFieldBorder()

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(tap)
    }

    private func updateCaptionFieldBorder() {
        let editing = captionTextView.isFirstResponder
        let stroke = editing ? accentColor
            : UIColor.kmDynamicColor(light: UIColor(netHex: 0xE3E1EE), dark: UIColor(netHex: 0x3A3742))
        captionTextView.layer.borderWidth = editing ? 1.5 : 1
        captionTextView.layer.borderColor = stroke.resolvedColor(with: captionBar.traitCollection).cgColor
    }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let info = notification.userInfo,
              let frame = (info[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else { return }
        let keyboardFrame = view.convert(frame, from: nil)
        let overlap = max(0, view.bounds.maxY - keyboardFrame.minY)
        let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        captionBarBottomConstraint.constant = -overlap
        UIView.animate(withDuration: duration) {
            self.view.layoutIfNeeded()
        }
    }
}

extension KMChatCustomCameraPreviewViewController: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) {
        captionPlaceholder.isHidden = !textView.text.isEmpty
        let fittingHeight = textView.sizeThatFits(CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude)).height
        textView.isScrollEnabled = fittingHeight > maxCaptionHeight
    }

    func textViewDidBeginEditing(_: UITextView) {
        updateCaptionFieldBorder()
    }

    func textViewDidEndEditing(_: UITextView) {
        updateCaptionFieldBorder()
    }
}

extension KMChatCustomCameraPreviewViewController: UIScrollViewDelegate {
    func viewForZooming(in _: UIScrollView) -> UIView? {
        return imageView
    }

    func scrollViewDidZoom(_: UIScrollView) {
        updateConstraintsForSize(size: view.bounds.size)
        view.layoutIfNeeded()
    }
}
