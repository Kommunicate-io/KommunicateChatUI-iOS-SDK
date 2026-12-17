//  KMChatConversationViewController.swift
//  KommunicateChatUI-iOS-SDK
//
//  Created by Mukesh Thawani on 04/05/17.
//

import AVFoundation
import AVKit
import KommunicateCore_iOS_SDK
import MobileCoreServices
import SafariServices
import UIKit
#if canImport(RichMessageKit)
    import RichMessageKit
#endif
// swiftlint:disable:next type_body_length
open class KMChatConversationViewController: KMChatBaseViewController, Localizable {
    var timerTask = Timer()

    public var viewModel: KMChatConversationViewModel! {
        willSet(updatedVM) {
            guard viewModel != nil else { return }
            if updatedVM.contactId == viewModel.contactId,
               updatedVM.channelKey == viewModel.channelKey,
               updatedVM.conversationProxy == viewModel.conversationProxy {
                isFirstTime = false
            } else {
                isFirstTime = true
            }
        }
    }

    /// Make this false if you want to use custom list view controller
    public var individualLaunch = true

    public var isAgentApp = false

    private var startVoiceModeOnOpen = false
    private var voiceModeLaunchTime: TimeInterval = 0
    private var microphonePermissionRequestID = 0
    private var isAwaitingMicrophonePermission = false
    private var isHidingVoiceModeUI = false
    private var chatBarHiddenBeforeVoiceMode = false
    private var tableBottomInsetBeforeVoiceMode: CGFloat = 0
    private var templateHeightBeforeVoiceMode: CGFloat?
    private var templateWasHiddenBeforeVoiceMode = true
    private var autoSuggestionWasHiddenBeforeVoiceMode = true
    private var autocompletionWasHiddenBeforeVoiceMode = true
    private var tableFooterViewBeforeVoiceMode: UIView?
    private lazy var voiceModeController = KMVoiceModeController(delegate: self)
    private lazy var voiceStatusView = KMVoiceStatusView()
    private lazy var voiceModeView: KMVoiceModeView = {
        let view = KMVoiceModeView()
        view.alpha = 0
        view.isHidden = true
        view.microphoneTapped = { [weak self] in
            guard let self = self else { return }
            if self.isVoiceModeActive {
                self.stopVoiceMode()
            } else {
                _ = self.startVoiceMode()
            }
        }
        view.closeTapped = { [weak self] in
            self?.closeVoiceMode()
        }
        view.statusChanged = { [weak self] text, state in
            self?.updateVoiceStatus(text, state: state)
        }
        return view
    }()
    
    public lazy var chatBar = KMChatChatBar(frame: CGRect.zero, configuration: self.configuration)
    public lazy var autocompleteManager: KMAutoCompleteManager = {
        let manager = KMAutoCompleteManager(
            textView: chatBar.textView,
            tableview: autocompletionView
        )
        manager.autocompletionDelegate = self
        return manager
    }()
    
    public lazy var autoSuggestionManager: KMAutoCompleteManager = {
        let manager = KMAutoCompleteManager(textView: chatBar.textView, tableview: autoSuggestionView)
        manager.autocompletionDelegate = self
        return manager
    }()

    public let autocompletionView: UITableView = {
        let tableview = UITableView(frame: CGRect.zero, style: .plain)
        tableview.backgroundColor = .kmDynamicColor(light: .white, dark: UIColor.appBarDarkColor())
        tableview.estimatedRowHeight = 50
        tableview.rowHeight = UITableView.automaticDimension
        tableview.separatorStyle = .none
        tableview.contentInset = UIEdgeInsets(top: 0, left: -5, bottom: 0, right: 0)
        return tableview
    }()
    
    public let autoSuggestionView: UITableView = {
        let tableview = UITableView(frame: CGRect.zero, style: .plain)
        tableview.backgroundColor = .kmDynamicColor(light: .white, dark: UIColor.appBarDarkColor())
        tableview.estimatedRowHeight = 25
        tableview.rowHeight = UITableView.automaticDimension
        tableview.separatorStyle = .none
        tableview.contentInset = UIEdgeInsets(top: 0, left: -5, bottom: 0, right: 0)
        return tableview
    }()

    open lazy var navigationBar = KMChatConversationNavBar(configuration: self.configuration, delegate: self)
    
    var suggestionArray: [String] = []
    var suggestionDict: [[String: Any]] = [[:]]
    var autoSuggestionApi: String = ""
    var isAutoSuggestionRichMessage: Bool = false
    var currentText: String = ""

    var contactService: ALContactService!
    let registerUserClientService = ALRegisterUserClientService()

    var loadingIndicator = KMChatLoadingIndicator(frame: .zero)
    
    public var collectEmailOnAwayMode: Bool = false

    /// See configuration.
    var isGroupDetailActionEnabled = true

    /// Check if view is loaded from notification
    private var isViewLoadedFromTappingOnNotification: Bool = false

    /// See configuration.
    private var isProfileTapActionEnabled = true
    
    private var botDelayTime = 0

    private var isFirstTime = true
    private var bottomConstraint: NSLayoutConstraint?
    private var leftMoreBarConstraint: NSLayoutConstraint?
    private var typingNoticeViewHeighConstaint: NSLayoutConstraint?
    private var backgroundViewChatBarBottomConstraint: NSLayoutConstraint?
    private var backgroundViewBottomConstraint: NSLayoutConstraint?
    private var replyViewChatBarBottomConstraint: NSLayoutConstraint?
    private var replyViewBottomConstraint: NSLayoutConstraint?
    var isJustSent: Bool = false

    // MQTT connection retry
    fileprivate var mqttRetryCount = 0
    fileprivate let maxMqttRetryCount = 3

    fileprivate var audioPlayer = KMChatAudioPlayer()

    fileprivate let moreBar = KMChatMoreBar(frame: .zero)
    fileprivate lazy var typingNoticeView = TypingNotice(localizedStringFileName: configuration.localizedStringFileName)
    fileprivate var alMqttConversationService: ALMQTTConversationService!
    fileprivate let activityIndicator = UIActivityIndicatorView(style: UIActivityIndicatorView.Style.medium)

    fileprivate var keyboardSize: CGRect?

    fileprivate var localizedStringFileName: String!
    fileprivate var profanityFilter: ProfanityFilter?
    var activeTextField: UITextField?
    var documentManager = KMChatDocumentManager()
    var pendingAttachment: KMChatPendingAttachment?
    lazy var photoPicker = KMChatPhotoPicker(
        localizationFileName: localizedStringFileName,
        selectionLimit: configuration.chatBar.photosSelectionLimit
    )

    fileprivate enum ActionType: String {
        case link
        case quickReply = "quick_reply"
    }

    fileprivate enum CardTemplateActionType: String {
        case link
        case submit
        case quickReply
    }

    fileprivate enum ConstraintIdentifier {
        static let contextTitleView = "contextTitleView"
        static let replyMessageViewHeight = "replyMessageViewHeight"
    }

    fileprivate enum Padding {
        enum ContextView {
            static let height: CGFloat = 100.0
        }

        enum ReplyMessageView {
            static let height: CGFloat = 70.0
        }
    }

    let cardTemplateMargin: CGFloat = KMChatGenericCardCell.Config.cardMargin

    var tableView: UITableView = {
        let tv = UITableView(frame: .zero, style: .grouped)
        tv.separatorStyle = .none
        tv.allowsSelection = false
        tv.clipsToBounds = true
        tv.keyboardDismissMode = UIScrollView.KeyboardDismissMode.onDrag
        tv.accessibilityIdentifier = "InnerChatScreenTableView"
        tv.backgroundColor = UIColor.clear
        return tv
    }()

    let unreadScrollButton: KMExtendedTouchAreaButton = {
        let button = KMExtendedTouchAreaButton()
        button.backgroundColor = UIColor.lightText
        let image = UIImage(named: "scrollDown", in: Bundle.km, compatibleWith: nil)
        button.setImage(image, for: .normal)
        button.layer.cornerRadius = 15
        return button
    }()

    open var backgroundView: UIView = {
        let view = UIView(frame: CGRect.zero)
        view.backgroundColor = UIColor.white
        return view
    }()

    open var contextTitleView: KMChatContextTitleView = {
        let contextView = KMChatContextTitleView(frame: CGRect.zero)
        contextView.backgroundColor = UIColor.orange
        return contextView
    }()

    open var conversationInfoView: KMConversationInfoView = {
        let contextView = KMConversationInfoView(frame: CGRect.zero)
        return contextView
    }()
    
    open var businessHourView: KMBusinessHoursView = {
        let contextView = KMBusinessHoursView(frame: CGRect.zero)
        return contextView
    }()
 
    open var templateView: KMChatTemplateMessagesView?

    open lazy var replyMessageView: KMChatReplyMessageView = {
        let view = KMChatReplyMessageView(frame: CGRect.zero, configuration: configuration)
        view.backgroundColor = UIColor.gray
        return view
    }()

    public var isChatBarHidden: Bool = false {
        didSet {
            chatBar.isHidden = isChatBarHidden
            UIView.performWithoutAnimation {
                backgroundViewChatBarBottomConstraint?.isActive = !isChatBarHidden
                replyViewChatBarBottomConstraint?.isActive = !isChatBarHidden
                backgroundViewBottomConstraint?.isActive = isChatBarHidden
                replyViewBottomConstraint?.isActive = isChatBarHidden
            }
            guard viewModel != nil, !viewModel.messageModels.isEmpty else { return }
            let indexPath = IndexPath(row: 0, section: viewModel.messageModels.count - 1)
            moveTableViewToBottom(indexPath: indexPath)
        }
    }

    public var isChatBarResticted: Bool = false {
        didSet {
            UIView.performWithoutAnimation {
                if isChatBarResticted {
                    chatBar.textView.textAlignment = .center
                    if chatBar.sendButton.constraints.isEmpty == false {
                        NSLayoutConstraint.deactivate(chatBar.sendButton.constraints)
                    }
                    chatBar.sendButton.isHidden = isChatBarResticted
                    chatBar.textView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10).isActive = true
                } else {
                    chatBar.lineImageView.trailingAnchor.constraint(equalTo: chatBar.sendButton.leadingAnchor, constant: -15).isActive = true
                    chatBar.textView.trailingAnchor.constraint(equalTo: chatBar.lineImageView.leadingAnchor).isActive = true
                    chatBar.sendButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10).isActive = true
                    chatBar.sendButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
                    chatBar.sendButton.heightAnchor.constraint(equalToConstant: 28).isActive = true
                    chatBar.sendButton.bottomAnchor.constraint(equalTo: chatBar.textView.bottomAnchor, constant: -7).isActive = true
                    chatBar.lineImageView.widthAnchor.constraint(equalToConstant: 2).isActive = true
                    chatBar.lineImageView.topAnchor.constraint(equalTo: chatBar.textView.topAnchor, constant: 10).isActive = true
                    chatBar.lineImageView.bottomAnchor.constraint(equalTo: chatBar.textView.bottomAnchor, constant: -10).isActive = true
                }
            }
            chatBar.toggleUserInteractionForViews(enabled: !isChatBarResticted)
            chatBar.textView.isUserInteractionEnabled = !isChatBarResticted
            chatBar.updateMediaViewVisibility(hide: isChatBarResticted)
            chatBar.textView.layoutIfNeeded()
        }
    }

    var contentOffsetDictionary: [AnyHashable: AnyObject]!

    public init(configuration: KMChatConfiguration,
                individualLaunch: Bool) {
        alMqttConversationService = ALMQTTConversationService.sharedInstance()
        self.individualLaunch = individualLaunch
        super.init(configuration: configuration)
        localizedStringFileName = configuration.localizedStringFileName
        contactService = ALContactService()
        configurePropertiesWith(configuration: configuration)
        chatBar.configuration = configuration
        typingNoticeView = TypingNotice(localizedStringFileName: configuration.localizedStringFileName)
    }

    public required init?(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
    }

    @available(*, unavailable)
    public required init(configuration _: KMChatConfiguration) {
        fatalError("init(configuration:) has not been implemented")
    }

    public func viewWillLoadFromTappingOnNotification() {
        isViewLoadedFromTappingOnNotification = true
    }
    
    // This wil stop the TTS if user taps back button in Conversation.
    open func stopTextToSpeechIfSpeaking() {
        KMTextToSpeech.shared.resetSynthesizer()
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    override open func addObserver() {
        NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillShowNotification,
            object: nil,
            queue: nil,
            using: { [weak self] notification in
                print("keyboard will show")

                let keyboardFrameValue = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey]
                guard
                    let weakSelf = self,
                    weakSelf.chatBar.isTextViewFirstResponder,
                    let keyboardSize = (keyboardFrameValue as? NSValue)?.cgRectValue
                else {
                    self?.scrollTableViewUpForActiveField(notification: notification)
                    return
                }

                weakSelf.keyboardSize = keyboardSize

                let tableView = weakSelf.tableView

                let keyboardHeight = -1 * keyboardSize.height
                if weakSelf.bottomConstraint?.constant == keyboardHeight { return }

                weakSelf.bottomConstraint?.constant = keyboardHeight

                weakSelf.view?.layoutIfNeeded()

                if tableView.isCellVisible(section: weakSelf.viewModel.messageModels.count - 1, row: 0) {
                    tableView.scrollToBottomByOfset(animated: false)
                } else if weakSelf.viewModel.messageModels.count > 1 {
                    weakSelf.unreadScrollButton.isHidden = false
                }
            }
        )

        NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: nil,
            using: { [weak self] notification in
                guard let weakSelf = self else { return }
                weakSelf.scrollTableViewDownForActiveField()

                let view = weakSelf.view
                weakSelf.bottomConstraint?.constant = 0
                let duration = (notification
                    .userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?
                                    .doubleValue ?? 0.05
                UIView.animate(withDuration: duration, animations: {
                    view?.layoutIfNeeded()
                }, completion: { _ in
                    guard let viewModel = weakSelf.viewModel else { return }
                    viewModel.sendKeyboardDoneTyping()
                })
            }
        )

        NotificationCenter.default.addObserver(forName: NSNotification.Name(rawValue: "newMessageNotification"), object: nil, queue: nil, using: { [weak self]
            notification in
            guard let weakSelf = self, weakSelf.viewModel != nil else { return }
            guard let list = notification.object as? [Any], !list.isEmpty, weakSelf.isViewLoaded else { return }
            weakSelf.addMessagesToList(list)
            weakSelf.newFormMessageAdded()
        })
        NotificationCenter.default.addObserver(forName: NSNotification.Name(rawValue: "notificationIndividualChat"), object: nil, queue: nil, using: {
            _ in
            print("notification individual chat received")
        })

        NotificationCenter.default.addObserver(forName: NSNotification.Name(rawValue: "report_DELIVERED"), object: nil, queue: nil, using: { [weak self]
            notification in
            guard
                let weakSelf = self,
                weakSelf.viewModel != nil,
                let key = notification.object as? String
            else { return }
            weakSelf.viewModel.updateDeliveryReport(messageKey: key, status: Int32(DELIVERED.rawValue))
            print("report delievered notification received")
        })

        NotificationCenter.default.addObserver(forName: NSNotification.Name(rawValue: "report_DELIVERED_READ"), object: nil, queue: nil, using: { [weak self]
            notification in
            guard
                let weakSelf = self,
                weakSelf.viewModel != nil,
                let key = notification.object as? String
            else { return }
            weakSelf.viewModel.updateDeliveryReport(messageKey: key, status: Int32(DELIVERED_AND_READ.rawValue))
            print("report delievered and read notification received")
        })

        NotificationCenter.default.addObserver(forName: NSNotification.Name(rawValue: "report_CONVERSATION_DELIVERED_READ"), object: nil, queue: nil, using: { [weak self]
            notification in
            guard
                let weakSelf = self,
                weakSelf.viewModel != nil,
                let key = notification.object as? String
            else { return }
            weakSelf.viewModel.updateStatusReportForConversation(contactId: key, status: Int32(DELIVERED_AND_READ.rawValue))
            print("report conversation delievered and read notification received")
        })

        NotificationCenter.default.addObserver(forName: NSNotification.Name(rawValue: "UPDATE_MESSAGE_SEND_STATUS"), object: nil, queue: nil, using: { [weak self]
            notification in
            print("Message sent notification received")
            guard
                let weakSelf = self,
                weakSelf.viewModel != nil,
                let message = notification.object as? KMCoreMessage
            else { return }
            weakSelf.viewModel.updateSendStatus(message: message)
        })

        NotificationCenter.default.addObserver(forName: NSNotification.Name(rawValue: "USER_DETAILS_UPDATE_CALL"), object: nil, queue: nil, using: { [weak self] notification in
            NSLog("update user detail notification received")
            guard
                let weakSelf = self,
                weakSelf.viewModel != nil,
                let userId = notification.object as? String
            else { return }
            weakSelf.updateUserDetail(userId)
        })

        NotificationCenter.default.addObserver(forName: NSNotification.Name(rawValue: "AL_GROUP_MESSAGE_METADATA_UPDATE"), object: nil, queue: nil, using: { [weak self] notification in
            if let messages = notification.object as? [KMCoreMessage] {
                for message in messages {
                    if let metadata = message.metadata, let deleteGroupMessageForAll = metadata["AL_DELETE_GROUP_MESSAGE_FOR_ALL"] as? String, deleteGroupMessageForAll == "true" {
                        guard
                            let weakSelf = self,
                            weakSelf.viewModel != nil 
                        else { return }
                        weakSelf.removeMessageFromConversation(message: message)
                    }
                }
            } else {
                NSLog("Failed to cast notification object to [KMCoreMessage]")
            }
        })
        
        NotificationCenter.default.addObserver(forName: NSNotification.Name(rawValue: "UPDATE_CHANNEL_NAME"), object: nil, queue: nil, using: { [weak self] _ in
            NSLog("update group name notification received")
            guard let weakSelf = self, weakSelf.viewModel != nil else { return }
            print("update group detail")
            guard weakSelf.viewModel.isGroup else { return }
            let alChannelService = KMCoreChannelService()
            guard let key = weakSelf.viewModel.channelKey,
                  let channel = alChannelService.getChannelByKey(key),
                  channel.name != nil
            else {
                return
            }
            let profile = weakSelf.viewModel.conversationProfileFrom(contact: nil, channel: channel)
            weakSelf.navigationBar.updateView(profile: profile)
            if #available(iOS 26.0, *) {
                weakSelf.navigationItem.rightBarButtonItems?.forEach {
                    $0.hidesSharedBackground = true
                }
                weakSelf.navigationItem.leftBarButtonItems?.forEach {
                    $0.hidesSharedBackground = true
                }
            }
            weakSelf.newMessagesAdded()
        })

        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { [weak self] _ in
            guard let weakSelf = self, weakSelf.viewModel != nil else { return }
            weakSelf.updateAssigneeDetails()
        }

        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            guard let weakSelf = self, weakSelf.viewModel != nil else { return }
            weakSelf.viewModel.sendKeyboardDoneTyping()
        }

        if individualLaunch {
            NotificationCenter.default.addObserver(self, selector: #selector(pushNotification(notification:)), name: Notification.Name("pushNotification"), object: nil)
        }
    }
    
    open func updateAssigneeDetails() {
        let isBotHandelingConversation = viewModel.isBotHandelingConversation()
        if configuration.chatBar.hideAttachmentOptionsForBotConvesations {
            chatBar.hideAllAttachmentButtonIcons(isHidden: isBotHandelingConversation)
        }
        if configuration.chatBar.hideChatBarForBotConvesations {
            if chatBar.isHidden != isBotHandelingConversation {
                isChatBarHidden = isBotHandelingConversation
            }
        }
        self.viewModel.currentConversationProfile(completion: { profile in
            guard let profile = profile else { return }
            self.navigationBar.updateView(profile: profile)
            if #available(iOS 26.0, *) {
                self.navigationItem.rightBarButtonItems?.forEach {
                    $0.hidesSharedBackground = true
                }
                self.navigationItem.leftBarButtonItems?.forEach {
                    $0.hidesSharedBackground = true
                }
            }
        })
        #if canImport(ChatProvidersSDK)
            guard KMZendeskChatHandler.shared.isZendeskEnabled(),
                  let channel = KMCoreChannelService().getChannelByKey(viewModel.channelKey),
                  isZendeskConversation(channel: channel),
                  !channel.isClosedConversation,
                  let assigneeUserId = channel.assigneeUserId,
                  let assignee = ALContactService().loadContact(byKey: "userId", value: assigneeUserId),
                  let roleType = assignee.roleType as? UInt32,
                  roleType == AL_APPLICATION_WEB_ADMIN.rawValue,
                  let channelKeyString = viewModel.channelKey?.stringValue else {
                return
            }
        
            KMZendeskChatHandler.shared.handedOffToAgent(groupId: channelKeyString, happendNow: true)
        #endif
    }
    
    open func updateAssigneeOnlineStatus(userId: String) {}
    
    open func showEmailCollectionUI() {}
    
    open func showInvalidEmail() {}
    
    open func awayModeEmailUpdated() {}
    
    open func awayModeEmailUpdatedSuccesfully() {}
    
    open func addMessagesToList(_ messageList: [Any]) {
        viewModel.addMessagesToList(messageList)
    }

    public func setStartVoiceModeOnOpen(_ start: Bool, launchTime: TimeInterval = Date().timeIntervalSince1970 * 1000) {
        startVoiceModeOnOpen = start
        voiceModeLaunchTime = start ? launchTime : 0
    }

    @discardableResult
    public func startVoiceMode() -> Bool {
        guard KMVoiceModeController.isVoiceModeAvailable,
              !isMessagingRestrictedForVoiceMode,
              let conversationID = viewModel?.channelKey?.int64Value
        else {
            return false
        }

        showVoiceModeUI()
        guard AVAudioSession.sharedInstance().recordPermission == .granted else {
            microphonePermissionRequestID += 1
            let requestID = microphonePermissionRequestID
            isAwaitingMicrophonePermission = true
            KMVoiceModeController.requestMicrophonePermission { [weak self] granted in
                guard let self = self, self.microphonePermissionRequestID == requestID else { return }
                self.isAwaitingMicrophonePermission = false
                if granted {
                    if !self.startVoiceMode() {
                        self.closeVoiceMode()
                    }
                } else {
                    self.closeVoiceMode()
                    let title = self.localizedString(
                        forKey: "Settings",
                        withDefaultValue: SystemMessage.LabelName.Settings,
                        fileName: self.localizedStringFileName
                    )
                    let message = self.localizedString(
                        forKey: "VoiceModePermission",
                        withDefaultValue: "Microphone access is required to use voice mode.",
                        fileName: self.localizedStringFileName
                    )
                    self.showAlertForApplicationSettings(title: title, message: message)
                }
            }
            return false
        }

        let shouldHandleWelcome = startVoiceModeOnOpen
        startVoiceModeOnOpen = false
        let started = voiceModeController.start(conversationID: conversationID)
        if started, shouldHandleWelcome {
            speakLaunchWelcomeMessageIfAvailable()
        }
        return started
    }

    public func stopVoiceMode() {
        voiceModeController.stop()
    }

    /// Voice mode must not send messages when the chat bar is disabled (blocked user, left group, restricted conversation).
    private var isMessagingRestrictedForVoiceMode: Bool {
        return !chatBar.voiceModeButton.isUserInteractionEnabled
    }

    public func closeVoiceMode() {
        // Invalidate any pending microphone permission callback.
        microphonePermissionRequestID += 1
        isAwaitingMicrophonePermission = false
        voiceModeController.stop()
        startVoiceModeOnOpen = false
        voiceModeLaunchTime = 0
        hideVoiceModeUI()
    }

    public var isVoiceModeActive: Bool {
        return voiceModeController.isActive
    }

    var isVoiceModeUIVisible: Bool {
        return !voiceModeView.isHidden
    }

    private func showVoiceModeUI(animated: Bool = true) {
        view.endEditing(true)
        if isHidingVoiceModeUI {
            // Voice mode reopened mid fade-out: finish the hide now so the overlay and layout are set up again below.
            voiceModeView.layer.removeAllAnimations()
            voiceModeView.isHidden = true
            isHidingVoiceModeUI = false
        }
        guard voiceModeView.isHidden else { return }

        chatBarHiddenBeforeVoiceMode = isChatBarHidden
        tableBottomInsetBeforeVoiceMode = tableView.contentInset.bottom
        tableFooterViewBeforeVoiceMode = tableView.tableFooterView
        templateWasHiddenBeforeVoiceMode = templateView?.isHidden ?? true
        autoSuggestionWasHiddenBeforeVoiceMode = autoSuggestionView.isHidden
        autocompletionWasHiddenBeforeVoiceMode = autocompletionView.isHidden
        if let heightConstraint = templateView?.constraints.first(where: { $0.firstAttribute == .height }) {
            templateHeightBeforeVoiceMode = heightConstraint.constant
            heightConstraint.constant = 0
        }
        templateView?.isHidden = true
        autoSuggestionView.isHidden = true
        autocompletionView.isHidden = true
        isChatBarHidden = true
        tableView.contentInset.bottom = max(tableBottomInsetBeforeVoiceMode, 140)
        var indicatorInsets = tableView.verticalScrollIndicatorInsets
        indicatorInsets.bottom = tableView.contentInset.bottom
        tableView.verticalScrollIndicatorInsets = indicatorInsets

        if voiceModeView.superview == nil {
            voiceModeView.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(voiceModeView)
            NSLayoutConstraint.activate([
                voiceModeView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                voiceModeView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                voiceModeView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
            ])
        }

        voiceModeView.isHidden = false
        view.bringSubviewToFront(voiceModeView)
        if animated {
            UIView.animate(withDuration: 0.2) {
                self.voiceModeView.alpha = 1
            }
        } else {
            voiceModeView.alpha = 1
        }
        positionVoiceStatusAfterLatestMessage()
    }

    private func updateVoiceStatus(
        _ text: String?,
        state: KMVoiceModeController.State
    ) {
        guard !voiceModeView.isHidden else { return }
        guard let text = text else {
            tableView.tableFooterView = tableFooterViewBeforeVoiceMode
            return
        }

        voiceStatusView.setText(text, state: state)
        voiceStatusView.frame = CGRect(
            x: 0,
            y: 0,
            width: tableView.bounds.width,
            height: KMVoiceStatusView.height
        )
        tableView.tableFooterView = voiceStatusView
        positionVoiceStatusAfterLatestMessage()
    }

    private func positionVoiceStatusAfterLatestMessage() {
        guard !voiceModeView.isHidden else { return }
        view.layoutIfNeeded()
        tableView.scrollToBottom(animated: false)
    }

    private func hideVoiceModeUI() {
        guard !voiceModeView.isHidden else { return }
        isHidingVoiceModeUI = true
        UIView.animate(withDuration: 0.16, animations: {
            self.voiceModeView.alpha = 0
        }, completion: { finished in
            // An interrupted fade means voice mode was shown again; keep the overlay visible.
            guard finished else { return }
            self.isHidingVoiceModeUI = false
            self.voiceModeView.isHidden = true
        })
        tableView.contentInset.bottom = tableBottomInsetBeforeVoiceMode
        tableView.tableFooterView = tableFooterViewBeforeVoiceMode
        tableFooterViewBeforeVoiceMode = nil
        if let height = templateHeightBeforeVoiceMode,
           let heightConstraint = templateView?.constraints.first(where: { $0.firstAttribute == .height }) {
            heightConstraint.constant = height
        }
        templateView?.isHidden = templateWasHiddenBeforeVoiceMode
        autoSuggestionView.isHidden = autoSuggestionWasHiddenBeforeVoiceMode
        autocompletionView.isHidden = autocompletionWasHiddenBeforeVoiceMode
        templateHeightBeforeVoiceMode = nil
        var indicatorInsets = tableView.verticalScrollIndicatorInsets
        indicatorInsets.bottom = tableBottomInsetBeforeVoiceMode
        tableView.verticalScrollIndicatorInsets = indicatorInsets
        isChatBarHidden = chatBarHiddenBeforeVoiceMode
    }

    @discardableResult
    private func handleVoiceBotMessage(_ message: KMChatMessageModel) -> Bool {
        guard !message.isMyMessage,
              message.messageType == .text,
              let sender = ALContactService().loadContact(byKey: "userId", value: message.contactId),
              sender.roleType == NSNumber(value: AL_BOT.rawValue)
        else {
            return false
        }
        let fallbackIdentifier = [
            message.createdAtTime?.stringValue ?? "0",
            message.contactId ?? "",
            message.message ?? ""
        ].joined(separator: ":")
        let identifier = message.identifier.isEmpty ? fallbackIdentifier : message.identifier
        let handled = voiceModeController.handleBotMessage(identifier: identifier, text: message.message)
        if handled {
            voiceModeLaunchTime = 0
        }
        return handled
    }

    private func speakLaunchWelcomeMessageIfAvailable() {
        guard voiceModeLaunchTime > 0 else { return }
        for message in viewModel.messageModels.reversed() {
            let createdAt = message.createdAtTime?.doubleValue ?? 0
            if createdAt >= voiceModeLaunchTime {
                handleVoiceBotMessage(message)
                if voiceModeLaunchTime == 0 {
                    return
                }
            }
        }
    }

    override open func removeObserver() {
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillShowNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: UIResponder.keyboardWillHideNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: "newMessageNotification"), object: nil)
        NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: "notificationIndividualChat"), object: nil)
        NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: "report_DELIVERED"), object: nil)
        NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: "report_DELIVERED_READ"), object: nil)
        NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: "report_CONVERSATION_DELIVERED_READ"), object: nil)
        NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: "UPDATE_MESSAGE_SEND_STATUS"), object: nil)
        NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: "USER_DETAILS_UPDATE_CALL"), object: nil)
        NotificationCenter.default.removeObserver(self, name: NSNotification.Name(rawValue: "UPDATE_CHANNEL_NAME"), object: nil)
        NotificationCenter.default.removeObserver(self, name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    override open func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        if UIApplication.sharedUIApplication()?.userInterfaceLayoutDirection == .rightToLeft {
            tableView.semanticContentAttribute = UISemanticContentAttribute.forceRightToLeft
        }
        
        bottomConstraint?.constant = 0
        bottomConstraint?.isActive = true
        if isChatBarHidden {
            backgroundViewBottomConstraint?.isActive = true
            replyViewBottomConstraint?.isActive = true
        }
        collectEmailOnAwayMode = false
        edgesForExtendedLayout = []
        activityIndicator.center = CGPoint(x: view.bounds.size.width / 2, y: view.bounds.size.height / 2)
        activityIndicator.color = UIColor.lightGray
        tableView.addSubview(activityIndicator)
        setUpRightNavigationButtons()
        setupNavigation()
        if individualLaunch {
            alMqttConversationService.mqttConversationDelegate = self
            alMqttConversationService.subscribeToConversation()
        }

        viewModel.delegate = self
        isAgentApp = KMCoreSettings.isAgentAppConfigurationEnabled()
        chatBar.setVoiceModeAvailable(KMVoiceModeController.isVoiceModeAvailable)
        refreshViewController()
//        setupConstraints()
        
        if isFirstTime {
            setupView()
        } else {
            tableView.reloadData()
        }
        if startVoiceModeOnOpen {
            showVoiceModeUI(animated: false)
        }
        contentOffsetDictionary = [NSObject: AnyObject]()
        print("id: ", viewModel.messageModels.first?.contactId as Any)
    }

    override open func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if startVoiceModeOnOpen, !startVoiceMode(), !isAwaitingMicrophonePermission {
            // Startup was refused; don't leave the overlay open.
            closeVoiceMode()
        }
    }

    override open func viewDidLoad() {
        super.viewDidLoad()
        KMHidePostCTAForm.shared.enabledHidePostCTAForm = configuration.hidePostFormSubmit
        KMHidePostCTAForm.shared.disableSelectionAfterSubmision = configuration.disableFormPostSubmit
        if let templates = viewModel.getMessageTemplates() {
            templateView = KMChatTemplateMessagesView(frame: CGRect.zero, viewModel: KMChatTemplateMessagesViewModel(messageTemplates: templates))
        }

        templateView?.messageSelected = { [weak self] template in
            self?.viewModel.selected(template: template, metadata: self?.configuration.messageMetadata)
        }
        
        setupConstraints()
        setRichMessageKitTheme()
        setupProfanityFilter()
    }

    override open func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.reloadCardTemplateSections()
        }
    }

    private func reloadCardTemplateSections() {
        let sectionCount = tableView.numberOfSections
        let sections = viewModel.messageModels.enumerated()
            .filter { $0.element.messageType == .cardTemplate && $0.offset < sectionCount }
            .map { $0.offset }
        guard !sections.isEmpty else { return }
        tableView.reloadSections(IndexSet(sections), with: .none)
    }

    override open func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if isFirstTime, tableView.isCellVisible(section: 0, row: 0) {
            tableView.scrollToBottomByOfset(animated: false)
            isFirstTime = false
        }
    }

    override open func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopAudioPlayer()
        chatBar.stopRecording(hide: true)
        closeVoiceMode()
        isChatBarHidden = false
        if individualLaunch {
            if alMqttConversationService != nil {
                alMqttConversationService.unsubscribeToConversation()
            }
        }
        unsubscribingChannel()
        self.invalidateTimerAndUpdateHeightConstraint()
        self.viewModel.timer.invalidate()
        isAutoSuggestionRichMessage = false
    }

    override func backTapped() {
        view.endEditing(true)
        viewModel.sendKeyboardDoneTyping()
        let popVC = navigationController?.popViewController(animated: true)
        if popVC == nil {
            dismiss(animated: true, completion: nil)
        }
    }

    override open func showAccountSuspensionView() {
        let accountVC = KMChatAccountSuspensionController(configuration: configuration)
        accountVC.isModalInPresentation = true
        accountVC.closePressed = { [weak self] in
            self?.dismiss(animated: true, completion: nil)
        }
        present(accountVC, animated: true, completion: nil)
        registerUserClientService.syncAccountStatus { response, error in
            guard error == nil, let response = response, response.isRegisteredSuccessfully() else {
                print("Failed to sync the account package status")
                return
            }
            print("Successfuly synced the account  package status")
        }
    }

    func setupView() {
        unreadScrollButton.isHidden = true
        unreadScrollButton.addTarget(self, action: #selector(unreadScrollDownAction(_:)), for: .touchUpInside)

        backgroundView.backgroundColor = UIColor.kmDynamicColor(light: configuration.backgroundColor, dark: configuration.backgroundDarkColor)
        prepareTable()
        if moreBar.isHidden {
            prepareMoreBar()
        }
        prepareChatBar()
        setupMemberMention()
        replyMessageView.closeButtonTapped = { [weak self] _ in
            self?.hideReplyMessageView()
        }
        replyMessageView.displayNames = { [weak self] userIds in
            self?.viewModel.displayNames(ofUserIds: userIds)
        }
    }

    open func checkUserBlock() {
        guard !viewModel.isGroup, let contactId = viewModel.contactId else { return }
        ALUserService().getUserDetail(contactId) { contact in
            guard let contact = contact, contact.block else {
                self.chatBar.enableChat()
                return
            }
            self.chatBar.disableChat(
                message: self.localizedString(
                    forKey: "UnblockToEnableChat",
                    withDefaultValue: SystemMessage.Information.UnblockToEnableChat,
                    fileName: self.configuration.localizedStringFileName
                )
            )
        }
    }

    open func isChannelLeft() {
        guard let channelKey = viewModel.channelKey, let channel = KMCoreChannelService().getChannelByKey(channelKey) else {
            return
        }
        // TODO: This returns nil sometimes. Find a better way.
        guard let members = KMCoreChannelService().getListOfAllUsers(inChannel: channelKey) as? [String] else {
            return
        }
        if channel.type != 6 && channel.type != 10 && !members.contains(KMCoreUserDefaultsHandler.getUserId()) {
            chatBar.disableChat(message: localizedString(forKey: "NotPartOfGroup", withDefaultValue: SystemMessage.Information.NotPartOfGroup, fileName: configuration.localizedStringFileName))
        } else {
            chatBar.enableChat()
        }
        // Disable group details for support group, open group and when user is not a member.
        navigationBar.disableTitleAction = channel.type == 10 || channel.type == 6 || !members.contains(KMCoreUserDefaultsHandler.getUserId())
    }

    func prepareContextView() {
        guard viewModel.isContextBasedChat else {
            toggleVisibilityOfContextTitleView(false)
            return
        }
        guard let topicDetail = viewModel.getContextTitleData() else {
            toggleVisibilityOfContextTitleView(false)
            return
        }
        contextTitleView.configureWith(value: topicDetail)
        toggleVisibilityOfContextTitleView(true)
    }
    
    public func prepareConversationInfoView() {
        guard let conversationInfoModel = configuration.conversationInfoModel else { return }
        conversationInfoView.configureViewWith(model: conversationInfoModel)
    }
    
    private var businessHourViewHeightConstraint: NSLayoutConstraint?

    public func prepareBusinessHoursInfoView(message: String, isVisible: Bool = false) {
        let appsetting = KMChatAppSettingsUserDefaults()
        businessHourView.configureMessage(message: message)
        businessHourView.backgroundColor = UIColor.kmDynamicColor(light: appsetting.getAppBarTintColor(), dark: UIColor.appBarDarkColor())
        let estimatedHeight = businessHourView.estimateHeightForMessage(message)
        businessHourViewHeightConstraint?.constant = isVisible ? estimatedHeight : 0

        UIView.animate(withDuration: 0.3) {
            self.view.layoutIfNeeded()
        }
    }
    
    @objc func conversationInfoViewTap(_: UITapGestureRecognizer) {
        KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.conversationInfoClick, data: nil)
    }

    private func toggleVisibilityOfContextTitleView(_ show: Bool) {
        contextTitleView.isHidden = !show
        let height: CGFloat = show ? Padding.ContextView.height : 0
        contextTitleView.constraint(
            withIdentifier: ConstraintIdentifier.contextTitleView
        )?
            .constant = height
    }

    private func setupConstraints() {
        var allViews = [backgroundView, contextTitleView, tableView, autocompletionView, autoSuggestionView, moreBar, chatBar, typingNoticeView, unreadScrollButton, replyMessageView, businessHourView, conversationInfoView]
        if let templateView = templateView {
            allViews.append(templateView)
        }
        view.addViewsForAutolayout(views: allViews)

        backgroundView.topAnchor.constraint(equalTo: contextTitleView.bottomAnchor).isActive = true
        backgroundView.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        backgroundView.trailingAnchor.constraint(equalTo: view.trailingAnchor).isActive = true
        var bottomAnchor: NSLayoutYAxisAnchor {
            if #available(iOS 11.0, *) {
                return view.safeAreaLayoutGuide.bottomAnchor
            } else {
                return view.bottomAnchor
            }
        }
        backgroundViewChatBarBottomConstraint = backgroundView.bottomAnchor.constraint(equalTo: chatBar.topAnchor)
        backgroundViewChatBarBottomConstraint?.isActive = true
        backgroundViewBottomConstraint = backgroundView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        let contextViewTopCons = contextTitleView.topAnchor.constraint(equalTo: view.topAnchor)
        contextViewTopCons.priority = .init(rawValue: 750)
        contextViewTopCons.isActive = true
        contextTitleView.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        contextTitleView.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
        contextTitleView.heightAnchor.constraintEqualToAnchor(constant: 0, identifier: ConstraintIdentifier.contextTitleView).isActive = true

        businessHourView.topAnchor.constraint(equalTo: contextTitleView.bottomAnchor).isActive = true
        businessHourView.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        businessHourView.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
        
        businessHourViewHeightConstraint = businessHourView.heightAnchor.constraint(equalToConstant: 0)
        businessHourViewHeightConstraint?.isActive = true
        
        conversationInfoView.topAnchor.constraint(equalTo: businessHourView.bottomAnchor).isActive = true
        conversationInfoView.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        conversationInfoView.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
        conversationInfoView.backgroundColor = UIColor.kmDynamicColor(light: configuration.conversationInfoModel?.backgroundColor ?? .gray, dark: configuration.conversationInfoModel?.darkBackgroundColor ?? .white)
        
        if configuration.conversationInfoModel == nil {
            conversationInfoView.heightAnchor.constraint(equalToConstant: 0).isActive = true
        }
        let gesture = UITapGestureRecognizer(target: self, action: #selector(conversationInfoViewTap(_:)))
        conversationInfoView.addGestureRecognizer(gesture)
        
        templateView?.bottomAnchor.constraint(equalTo: typingNoticeView.topAnchor, constant: -5.0).isActive = true
        templateView?.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 5.0).isActive = true
        templateView?.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -10.0).isActive = true
        templateView?.heightAnchor.constraint(equalToConstant: 45).isActive = true

        tableView.topAnchor.constraint(equalTo: conversationInfoView.bottomAnchor).isActive = true
        tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor).isActive = true
        tableView.bottomAnchor.constraint(equalTo: (templateView != nil) ? templateView!.topAnchor : typingNoticeView.topAnchor).isActive = true

        autocompletionView.bottomAnchor
            .constraint(equalTo: typingNoticeView.topAnchor).isActive = true
        autocompletionView.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        autocompletionView.trailingAnchor.constraint(equalTo: view.trailingAnchor).isActive = true
        autoSuggestionView.bottomAnchor
            .constraint(equalTo: typingNoticeView.topAnchor).isActive = true
        autoSuggestionView.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        autoSuggestionView.trailingAnchor.constraint(equalTo: view.trailingAnchor).isActive = true

        typingNoticeViewHeighConstaint = typingNoticeView.heightAnchor.constraint(equalToConstant: 0)
        typingNoticeViewHeighConstaint?.isActive = true

        typingNoticeView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8).isActive = true
        typingNoticeView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12).isActive = true
        typingNoticeView.bottomAnchor.constraint(equalTo: replyMessageView.topAnchor).isActive = true
        chatBar.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
        chatBar.trailingAnchor.constraint(equalTo: view.trailingAnchor).isActive = true
        if !isChatBarHidden {
            bottomConstraint = chatBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            bottomConstraint?.isActive = true
        } else {
            bottomConstraint = replyMessageView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            bottomConstraint?.isActive = true
        }
//        chatBar.leadingAnchor.constraint(equalTo: view.leadingAnchor).isActive = true
//        chatBar.trailingAnchor.constraint(equalTo: view.trailingAnchor).isActive = true
//        bottomConstraint = chatBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
//        bottomConstraint?.isActive = true

        replyMessageView.leadingAnchor.constraint(
            equalTo: view.leadingAnchor
        ).isActive = true
        replyMessageView.trailingAnchor.constraint(
            equalTo: view.trailingAnchor
        ).isActive = true
        replyMessageView.heightAnchor.constraintEqualToAnchor(
            constant: 0,
            identifier: ConstraintIdentifier.replyMessageViewHeight
        )
        .isActive = true
        replyViewChatBarBottomConstraint = replyMessageView.bottomAnchor.constraint(equalTo: chatBar.topAnchor, constant: 0)
        replyViewChatBarBottomConstraint?.isActive = true
        replyViewBottomConstraint = replyMessageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: 0)

        unreadScrollButton.heightAnchor.constraint(equalToConstant: 30).isActive = true
        unreadScrollButton.widthAnchor.constraint(equalToConstant: 30).isActive = true
        unreadScrollButton.trailingAnchor.constraint(equalTo: tableView.trailingAnchor, constant: -10).isActive = true
        unreadScrollButton.bottomAnchor.constraint(equalTo: replyMessageView.topAnchor, constant: -10).isActive = true

        leftMoreBarConstraint = moreBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: 56)
        leftMoreBarConstraint?.isActive = true
    }

    private func setupNavigation() {
        if let navBar = navigationController?.navigationBar {
            let titleColor = navBar.titleTextAttributes?[.foregroundColor] as? UIColor ?? .black
            loadingIndicator.set(titleColor)
            navigationBar.setupAppearance(navBar)
        }
        var items: [UIBarButtonItem] = navigationItem.leftBarButtonItems ?? []
        guard !items.contains(where: { $0.customView == navigationBar }) else { return }
        items.append(UIBarButtonItem(customView: navigationBar))
        navigationItem.leftBarButtonItems = items
        configureNavigationBarButtonsForIOS26()
    }

    private func prepareTable() {
        let gesture = UITapGestureRecognizer(target: self, action: #selector(tableTapped(gesture:)))
        gesture.numberOfTapsRequired = 1
        tableView.addGestureRecognizer(gesture)

        tableView.delegate = self
        tableView.dataSource = self
        tableView.allowsSelection = false
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        tableView.scrollIndicatorInsets = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)

        tableView.sectionHeaderHeight = 0.0
        tableView.sectionFooterHeight = 0.0
        tableView.tableHeaderView = UIView(frame: CGRect(x: 0.0, y: 0.0, width: tableView.bounds.size.width, height: 0.1))
        tableView.tableFooterView = UIView(frame: CGRect(x: 0.0, y: 0.0, width: tableView.bounds.size.width, height: 8))

        if #available(iOS 11.0, *) {
            tableView.contentInsetAdjustmentBehavior = UIScrollView.ContentInsetAdjustmentBehavior.never
        }
        tableView.estimatedRowHeight = 0

        tableView.register(KMChatMyMessageCell.self)
        tableView.register(KMChatFriendMessageCell.self)
        tableView.register(KMChatMyPhotoPortalCell.self)
        tableView.register(KMChatMyPhotoLandscapeCell.self)

        tableView.register(KMChatFriendPhotoPortalCell.self)
        tableView.register(KMChatFriendPhotoLandscapeCell.self)

        tableView.register(KMChatMyVoiceCell.self)
        tableView.register(KMChatFriendVoiceCell.self)
        tableView.register(KMChatInformationCell.self)
        tableView.register(KMChatInternalNoteCell.self)
        tableView.register(KMChatMyLocationCell.self)
        tableView.register(KMChatFriendLocationCell.self)
        tableView.register(KMChatMyVideoCell.self)
        tableView.register(KMChatFriendVideoCell.self)
        tableView.register(KMChatMyGenericCardMessageCell.self)
        tableView.register(KMChatFriendGenericCardMessageCell.self)
        tableView.register(KMChatFriendMessageQuickReplyCell.self)
        tableView.register(KMChatMyMessageQuickReplyCell.self)
        tableView.register(KMChatMyMessageButtonCell.self)
        tableView.register(KMChatFriendMessageButtonCell.self)
        tableView.register(KMChatMyMessageListTemplateCell.self)
        tableView.register(KMChatFriendMessageListTemplateCell.self)
        tableView.register(KMChatMyDocumentCell.self)
        tableView.register(KMChatFriendDocumentCell.self)
        tableView.register(SentImageMessageCell.self)
        tableView.register(ReceivedImageMessageCell.self)
        tableView.register(ReceivedFAQMessageCell.self)
        tableView.register(SentFAQMessageCell.self)
        tableView.register(SentButtonsCell.self)
        tableView.register(ReceivedButtonsCell.self)

        tableView.register(KMChatMyLinkPreviewCell.self)
        tableView.register(KMChatFriendLinkPreviewCell.self)
        tableView.register(KMChatMyFormCell.self)
        tableView.register(KMChatFriendFormCell.self)
        tableView.register(KMStaticTopMessageCell.self)
        tableView.register(KMMyVideoTemplateCell.self)
        tableView.register(KMFriendVideoTemplateCell.self)
        tableView.register(KMFriendSourceURLViewCell.self)
        tableView.register(KMTypingIndicator.self)
    }

    private func prepareMoreBar() {
        moreBar.bottomAnchor.constraint(equalTo: chatBar.topAnchor).isActive = true
        moreBar.isHidden = true
        moreBar.setHandleAction { [weak self] _ in
            self?.hideMoreBar()
        }
    }

    public func configureChatBar() {
        self.chatBar.setDefaultText(self.viewModel.prefilledMessage ?? "")
        if self.viewModel.isOpenGroup {
            self.chatBar.updateMediaViewVisibility(hide: true)
            self.chatBar.hideMicButton()
        } else {
            self.chatBar.updateMediaViewVisibility()
        }
        if KMCoreSettings.isAgentAppConfigurationEnabled(),
            KMCoreUserDefaultsHandler.isTeamModeEnabled() {
            self.checkRestrictedMesssaging()
        }
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func prepareChatBar() {
        let isBotHandelingConversation = viewModel.isBotHandelingConversation()
        if configuration.chatBar.hideChatBarForBotConvesations && isBotHandelingConversation {
            chatBar.isHidden = true
        }
        if configuration.chatBar.hideAttachmentOptionsForBotConvesations {
            chatBar.hideAllAttachmentButtonIcons(isHidden: isBotHandelingConversation)
        }
        // Update ChatBar's top view which contains send button and the text view.
        chatBar.grayView.backgroundColor = UIColor.kmDynamicColor(light: configuration.backgroundColor, dark: configuration.backgroundDarkColor)

        // Update background view's color which contains all the attachment options.
        chatBar.bottomBackgroundColor = UIColor.kmDynamicColor(light: configuration.chatBarAttachmentViewBackgroundColor, dark: configuration.chatBarAttachmentViewDarkBackgroundColor)

        chatBar.textView.textColor = chatBar.textView.textColor == .text(.black00) ? UIColor.kmDynamicColor(light: UIColor.black, dark: UIColor.white) : chatBar.textView.textColor
        chatBar.poweredByMessageTextView.hyperLink(mutableAttributedString: NSMutableAttributedString(string: "Powered by Kommunicate.io"),
                                                   url: URL(string: "https://kommunicate.io")!,
                                                   clickString: "Kommunicate.io")

        if viewModel.showPoweredByMessage() { chatBar.showPoweredByMessage() }
        chatBar.accessibilityIdentifier = "chatBar"
        chatBar.setComingSoonDelegate(delegate: view)
        documentManager.delegate = self
        photoPicker.delegate = self
        chatBar.onSendAttachment = { [weak self] text in
            self?.sendPendingAttachment(text: text)
        }
        chatBar.onAttachmentRemoved = { [weak self] in
            self?.pendingAttachment = nil
        }
        chatBar.action = { [weak self] action in

            guard let weakSelf = self else {
                return
            }

            if case .more = action {
                if weakSelf.moreBar.isHidden == true {
                    weakSelf.showMoreBar()
                } else {
                    weakSelf.hideMoreBar()
                }

                return
            }

            weakSelf.hideMoreBar()

            switch action {
            case let .sendText(button, message):
                let message = message
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                if message.string.count < 1 {
                    return
                }

                button.isUserInteractionEnabled = false
                weakSelf.viewModel.sendKeyboardDoneTyping()

                weakSelf.chatBar.clear()
                weakSelf.autocompleteManager.cancelAndHide()
                weakSelf.autoSuggestionManager.cancelAndHide()

                guard weakSelf.isMessageAllowedByProfanityFilter(message.string) else {
                    button.isUserInteractionEnabled = true
                    return
                }

                var messageMetadata = self?.configuration.messageMetadata
                let mentionHandler = MessageMentionEncoder(message: message)
                var messageToSend = message.string
                if mentionHandler.containsMentions {
                    messageToSend = mentionHandler.replaceMentionsWithKeys().string
                    let metadataForMentions = mentionHandler.metadataForMentions() ?? [:]
                    // In case of a key match using the value set in config
                    messageMetadata = (messageMetadata ?? [:])
                        .merging(metadataForMentions) { current, _ in current }
                }
                weakSelf.isJustSent = true
                print("About to send this message: ", messageToSend)
                weakSelf.viewModel.send(message: messageToSend, isOpenGroup: weakSelf.viewModel.isOpenGroup, metadata: messageMetadata)
                button.isUserInteractionEnabled = true
            case .chatBarTextChange:

                weakSelf.viewModel.sendKeyboardBeginTyping()

                UIView.animate(withDuration: 0.05, animations: { () in
                    weakSelf.view.layoutIfNeeded()
                }, completion: { [weak self] _ in

                    guard let weakSelf = self else {
                        return
                    }

                    if weakSelf.tableView.isAtBottom == true, weakSelf.isJustSent == false {
                        weakSelf.tableView.scrollToBottomByOfset(animated: false)
                    }
                })
            case let .sendVoice(voice):
                weakSelf.viewModel.send(voiceMessage: voice as Data, metadata: self?.configuration.messageMetadata)

            case .voiceMode:
                _ = weakSelf.startVoiceMode()

            case .startVideoRecord:
                KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.videoButtonClicked, data: nil)
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    AVCaptureDevice.requestAccess(for: AVMediaType.video, completionHandler: {
                        granted in
                        DispatchQueue.main.async {
                            if granted {
                                let imagePicker = UIImagePickerController()
                                imagePicker.delegate = self
                                imagePicker.allowsEditing = true
                                imagePicker.sourceType = .camera
                                imagePicker.mediaTypes = [kUTTypeMovie as String]
                                UIViewController.topViewController()?.present(imagePicker, animated: true, completion: nil)
                            } else {
                                let msg = weakSelf.localizedString(
                                    forKey: "EnableCameraPermissionMessage",
                                    withDefaultValue: SystemMessage.Camera.cameraPermission,
                                    fileName: weakSelf.localizedStringFileName
                                )
                                let title = weakSelf.localizedString(forKey: "Settings", withDefaultValue: SystemMessage.LabelName.Settings, fileName: weakSelf.localizedStringFileName)
                                weakSelf.showAlertForApplicationSettings(title: title, message: msg)
                            }
                        }
                    })
                } else {
                    let msg = weakSelf.localizedString(forKey: "CameraNotAvailableMessage", withDefaultValue: SystemMessage.Camera.CamNotAvailable, fileName: weakSelf.localizedStringFileName)
                    let title = weakSelf.localizedString(forKey: "CameraNotAvailableTitle", withDefaultValue: SystemMessage.Camera.camNotAvailableTitle, fileName: weakSelf.localizedStringFileName)
                    weakSelf.showAlertForApplicationSettings(title: title, message: msg)
                }
            case .showImagePicker:
                KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.attachmentOptionClicked, data: ["attachmentType": "Image/Video"])
                if #available(iOS 14, *), weakSelf.configuration.isNewSystemPhotosUIEnabled {
                    weakSelf.photoPicker.openGallery(from: weakSelf)
                } else {
                    guard let vc = KMChatCustomPickerViewController.makeInstanceWith(delegate: weakSelf, and: weakSelf.configuration)
                    else {
                        return
                    }
                    weakSelf.present(vc, animated: true, completion: nil)
                }
            case .showLocation:
                KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.locationButtonClicked, data: nil)
                let storyboard = UIStoryboard.name(storyboard: UIStoryboard.Storyboard.mapView, bundle: Bundle.km)

                guard let nav = storyboard.instantiateInitialViewController() as? KMChatBaseNavigationViewController else { return }
                guard let mapViewVC = nav.viewControllers.first as? KMChatMapViewController else { return }
                mapViewVC.delegate = self
                mapViewVC.setConfiguration(weakSelf.configuration)
                self?.present(nav, animated: true, completion: {})
            case let .cameraButtonClicked(button):
                KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.cameraButtonClicked, data: nil)
                guard let vc = KMChatCustomCameraViewController.makeInstanceWith(delegate: weakSelf, and: weakSelf.configuration, allowsCaption: true)
                else {
                    button.isUserInteractionEnabled = true
                    return
                }
                weakSelf.present(vc, animated: true, completion: nil)
                button.isUserInteractionEnabled = true
            case .showDocumentPicker:
                KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.attachmentOptionClicked, data: ["attachmentType": "Document"])
                weakSelf.documentManager.showPicker(from: weakSelf)
            case .languageSelection:
                weakSelf.showLanguageSelection()
            default:
                print("Not available")
            }
        }
    }
    
    public func updatePlaceholder() {
        guard let _ = viewModel.lastMessage?.messageModel.isCustomDataRichMessage(),
              let placeholder = viewModel.lastMessage?.messageModel.getKmField()?.placeholder else {
            return
        }
        chatBar.placeHolder.text = placeholder
    }
    
    private func showLanguageSelection() {
        let controller = KMChatMultipleLanguageSelectionViewController(config: configuration)
        controller.closeButtonTapped = {
            controller.dismiss(animated: true)
        }
        controller.languageSelected = { [weak self] language in
            guard let self = self else { return }
            self.chatBar.micButton.updateLanguage(code: language.code)
            self.addLanguageToMetadata(language: language.code)
            if language.sendMessageOnClick,
               let message = language.messageToSend,
               !message.isEmpty {
                self.viewModel.send(message: message, metadata: self.configuration.messageMetadata)
            }
            controller.dismiss(animated: true)
        }
        present(controller, animated: true, completion: nil)
    }
    
    open func addLanguageToMetadata(language: String) {}

    private func setupProfanityFilter() {
        func makeProfanityFilter(
            withRegexPattern pattern: String,
            andFileName filename: String
        ) throws -> ProfanityFilter? {
            switch (pattern, filename) {
            case ("", ""):
                return nil
            case let (pattern, ""):
                return (try ProfanityFilter(restrictedMessageRegex: pattern))
            case let ("", filename):
                return (try ProfanityFilter(fileName: filename))
            case let (pattern, filename):
                return (try ProfanityFilter(fileName: filename, restrictedMessageRegex: pattern))
            }
        }

        do {
            profanityFilter = try makeProfanityFilter(
                withRegexPattern: configuration.restrictedMessageRegexPattern,
                andFileName: configuration.restrictedWordsFileName
            )
        } catch {
            print("Error while setting up profanity filter: \(error.localizedDescription)")
        }
    }

    func isMessageAllowedByProfanityFilter(_ message: String) -> Bool {
        guard let profanityFilter = profanityFilter,
              profanityFilter.containsRestrictedWords(text: message) else {
            return true
        }

        let alert = UIAlertController(
            title: localizedString(
                forKey: "profaneWordsTitle",
                withDefaultValue: SystemMessage.Warning.profaneWordsTitle,
                fileName: localizedStringFileName
            ),
            message: localizedString(
                forKey: "profaneWordsMessage",
                withDefaultValue: SystemMessage.Warning.profaneWordsMessage,
                fileName: localizedStringFileName
            ),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(
            title: localizedString(
                forKey: "OkMessage",
                withDefaultValue: SystemMessage.ButtonName.ok,
                fileName: localizedStringFileName
            ),
            style: .cancel
        ))
        present(alert, animated: true)
        return false
    }

    private func setupMemberMention() {
        if configuration.isMemberMentionEnabled {
            autocompleteManager.registerPrefix(
                prefix: MessageMention.Prefix,
                configuration: KMAutoCompleteItemConfiguration.memberMention,
                cellType: KMMentionAutoCompleteCell.self
            )
        }
    }

    // MARK: public Control Typing notification

    func setTypingNoticeDisplayName(displayName: String) {
        typingNoticeView.setDisplayName(displayName: displayName)
    }

    @objc func tableTapped(gesture _: UITapGestureRecognizer) {
        hideMoreBar()
        view.endEditing(true)
    }

    /// Call this method after proper viewModel initialization
    open func refreshViewController() {
        KMTextToSpeech.shared.resetSynthesizer()
        clearAndReloadTable()
        updateConversationProfile()
        prepareContextView()
        prepareConversationInfoView()
        configureChatBar()
        // Check for group left
        isChannelLeft()
        checkUserBlock()
        subscribeChannelToMqtt()
        viewModel.prepareController()
    }

    @objc open func pushNotification(notification: NSNotification) {
        print("Push notification received in KMChatConversationViewController: ", notification.object ?? "")
        let (notifData, _) = NotificationHelper().notificationInfo(notification as Notification)
        guard
            isViewLoaded,
            view.window != nil,
            let notificationData = notifData,
            !NotificationHelper().isNotificationForActiveThread(notificationData)
        else { return }
        unsubscribingChannel()
        viewModel.contactId = notificationData.userId
        viewModel.channelKey = notificationData.groupId
        var convProxy: KMCoreConversationProxy?
        if let convId = notificationData.conversationId,
           let conversationProxy = KMCoreConversationService().getConversationByKey(convId) {
            convProxy = conversationProxy
        }
        viewModel.conversationProxy = convProxy
        viewModel.prefilledMessage = nil
        viewWillLoadFromTappingOnNotification()
        refreshViewController()
    }

    /// Call this before changing viewModel contents
    public func unsubscribingChannel() {
        guard viewModel != nil, alMqttConversationService != nil else { return }
        if !viewModel.isOpenGroup {
            alMqttConversationService.sendTypingStatus(
                KMCoreUserDefaultsHandler.getApplicationKey(),
                userID: viewModel.contactId,
                andChannelKey: viewModel.channelKey,
                typing: false
            )
            alMqttConversationService.unSubscribe(toChannelConversation: viewModel.channelKey)
        } else {
            alMqttConversationService.unSubscribe(toOpenChannel: viewModel.channelKey)
        }
    }
    
    // Disables replies if the conversation is resolved and restart button is hidden.
    open func isConversationResolvedAndReplyEnabled() -> Bool {
        guard let channel = KMCoreChannelService().getChannelByKey(viewModel.channelKey) else {
            return true
        }
        return !channel.isClosedConversation || !configuration.hideRestartConversationButton
    }

    public func scrollViewWillBeginDecelerating(_: UIScrollView) {
        UIMenuController.shared.hideMenu()
        hideMoreBar()
    }
    
    public func showNewTypingLabel(status: Bool, isAgentApp: Bool = false) {
        if status {
            self.viewModel.addTypingIndicatorMessage(isAgentApp)
        } else {
            self.viewModel.removeTypingIndicatorMessage()
        }
    }
    
    // Called from the parent VC
    public func showTypingLabel(status: Bool, userId: String) {
        /// Don't show typing status when contact is blocked
        guard let contact = ALContactService().loadContact(byKey: "userId", value: userId),
            !contact.block,
            !contact.blockBy
        else { return }
        // Check For status false...disable the timer directly
        if !status {
            timerTask.invalidate()
            typingNoticeViewHeighConstaint?.constant = 0
        }
        
        guard typingNoticeViewHeighConstaint?.constant == 0 else { return }
        
        if status {
            let userDefaults = UserDefaults(suiteName: "group.kommunicate.sdk") ?? .standard
            botDelayTime = userDefaults.integer(forKey: "BOT_MESSAGE_DELAY_INTERVAL") / 1000
            // Add Delay only for Bot
            if botDelayTime > 0 && contact.roleType == NSNumber(value: AL_BOT.rawValue) {
               let timeInterval = TimeInterval(botDelayTime)
               if timerTask.isValid {
                   Timer.scheduledTimer(timeInterval: (timeInterval + 1), target: self, selector: #selector(delayedSecondTimer(timer:)), userInfo: nil, repeats: true)
               } else {
                   // to give some time gap between previous to next
                   self.timerTask = Timer.scheduledTimer(timeInterval: timeInterval - 0.3, target: self, selector: #selector(self.invalidateTimerAndUpdateHeightConstraint), userInfo: nil, repeats: false)
               }
           } else {
               timerTask = Timer.scheduledTimer(timeInterval: 30.0, target: self, selector: #selector(invalidateTimerAndUpdateHeightConstraint), userInfo: nil, repeats: false)
           }
        }
        
        typingNoticeViewHeighConstaint?.constant = status ? 30 : 0
        view.layoutIfNeeded()
        
        if tableView.isAtBottom {
            tableView.scrollToBottomByOfset(animated: false)
        }

        if configuration.showNameWhenUserTypesInGroup {
            guard let name = nameForTypingStatusUsing(userId: userId) else {
                return
            }
            setTypingNoticeDisplayName(displayName: name)
        } else {
            let name = defaultNameForTypingStatus()
            setTypingNoticeDisplayName(displayName: name)
        }
    }

    @objc public func invalidateTimerAndUpdateHeightConstraint() {
        timerTask.invalidate()
        typingNoticeViewHeighConstaint?.constant = 0
    }
    
    @objc func delayedSecondTimer(timer: Timer) {
        let timeInterval = TimeInterval(botDelayTime)
        timer.invalidate()
        self.typingNoticeViewHeighConstaint?.constant = 0
        Timer.scheduledTimer(timeInterval: timeInterval, target: self, selector: #selector(invalidateTimerAndUpdateHeightConstraint), userInfo: nil, repeats: false)
    }
    
    public func syncAutoSuggestionMessage(message: KMCoreMessage?) {
        guard let message = message else { return }
        if message.isAutoSuggestion(), !KMCoreSettings.isAgentAppConfigurationEnabled() {
            setupAutoSuggestion(message)
        }
    }
    
    public func sync(message: KMCoreMessage) {
        /// Return if message is sent by loggedin user
        guard !message.isSentMessage() else { return }
        if message.isAutoSuggestion(), !KMCoreSettings.isAgentAppConfigurationEnabled() {
            setupAutoSuggestion(message)
        }
        guard !viewModel.isOpenGroup else {
            viewModel.syncOpenGroup(message: message)
            return
        }
        guard !configuration.isInAppNotificationBannerDisabled else {
            return
        }
        guard message.conversationId == nil || message.conversationId != viewModel.conversationProxy?.id else {
            return
        }
        if let groupId = message.groupId, groupId != viewModel.channelKey {
            let notificationView = ALNotificationView(alMessage: message, withAlertMessage: message.message)
            notificationView?.showNativeNotificationWithcompletionHandler {
                _ in

                self.viewModel.contactId = nil
                self.viewModel.prefilledMessage = nil
                self.viewModel.channelKey = groupId
                self.viewModel.isFirstTime = true
                self.refreshViewController()
            }
        } else if message.groupId == nil, let contactId = message.contactId, contactId != viewModel.contactId {
            let notificationView = ALNotificationView(alMessage: message, withAlertMessage: message.message)
            notificationView?.showNativeNotificationWithcompletionHandler {
                _ in
                self.viewModel.contactId = contactId
                self.viewModel.channelKey = nil
                self.viewModel.prefilledMessage = nil
                self.viewModel.isFirstTime = true
                self.refreshViewController()
            }
        }
        // If zendesk chat is integrated and the message is an assignment(to human) message , then initialize the zendesk sdk
    }

    public func updateDeliveryReport(messageKey: String?, contactId _: String?, status: Int32?) {
        guard let key = messageKey, let status = status else {
            return
        }
        viewModel.updateDeliveryReport(messageKey: key, status: status)
    }

    public func updateStatusReport(contactId: String?, status: Int32?) {
        guard let id = contactId, let status = status else {
            return
        }
        viewModel.updateStatusReportForConversation(contactId: id, status: status)
    }

    private func defaultNameForTypingStatus() -> String {
        if viewModel.isGroup == true {
            return "Somebody"
        } else {
            return title ?? ""
        }
    }

    private func nameForTypingStatusUsing(userId: String) -> String? {
        guard let contact = contactService.loadContact(byKey: "userId", value: userId) else {
            return nil
        }
        if contact.block || contact.blockBy {
            return nil
        }
        return contact.getDisplayName()
    }

    public func subscribeChannelToMqtt() {
        guard viewModel != nil, alMqttConversationService != nil else { return }
        let channelService = KMCoreChannelService()
        if viewModel.isGroup, let groupId = viewModel.channelKey, !channelService.isChannelLeft(groupId), !KMCoreChannelService.isChannelDeleted(groupId) {
            if !viewModel.isOpenGroup {
                alMqttConversationService.subscribe(toChannelConversation: groupId)
            } else {
                alMqttConversationService.subscribe(toOpenChannel: groupId)
            }
        } else if !viewModel.isGroup {
            alMqttConversationService.subscribe(toChannelConversation: nil)
        }
        if viewModel.isGroup, KMCoreUserDefaultsHandler.isUserLoggedInUserSubscribedMQTT() {
            alMqttConversationService.unSubscribe(toChannelConversation: nil)
        }
    }

    @objc func unreadScrollDownAction(_: UIButton) {
        tableView.scrollToBottom()
        unreadScrollButton.isHidden = true
    }

    func attachmentViewDidTapDownload(view: UIView, indexPath: IndexPath) {
        guard let message = viewModel.messageForRow(indexPath: indexPath) else { return }
        viewModel.downloadAttachment(message: message, view: view)
    }

    func attachmentViewDidTapUpload(view: UIView, indexPath: IndexPath) {
        guard ALDataNetworkConnection.checkDataNetworkAvailable() else {
            let notificationView = ALNotificationView()
            notificationView.noDataConnectionNotificationView()
            return
        }
        viewModel.uploadImage(view: view, indexPath: indexPath)
    }

    func attachmentViewDidTapUploadVideo(view: UIView, indexPath: IndexPath) {
        guard ALDataNetworkConnection.checkDataNetworkAvailable() else {
            let notificationView = ALNotificationView()
            notificationView.noDataConnectionNotificationView()
            return
        }
        viewModel.uploadVideo(view: view, indexPath: indexPath)
    }

    func attachmentUploadDidCompleteWith(response: Any?, indexPath: IndexPath) {
        viewModel.uploadAttachmentCompleted(responseDict: response, indexPath: indexPath)
    }

    func isCellVisible(identifier: String) -> Bool {
        guard let index = viewModel.sectionFor(identifier: identifier) else { return false }
        let cell = tableView.cellForRow(at: IndexPath(row: 0, section: index)) as? KMChatChatBaseCell<KMChatMessageViewModel>
        return cell != nil
    }

    func messageAvatarViewDidTap(messageVM: KMChatMessageViewModel, indexPath _: IndexPath) {
        // Open chat thread
        guard viewModel.isGroup, isProfileTapActionEnabled else { return }

        // Get the user id of that user
        guard let receiverId = messageVM.receiverId else { return }

        let vm = KMChatConversationViewModel(contactId: receiverId, channelKey: nil, localizedStringFileName: configuration.localizedStringFileName)
        let conversationVC = KMChatConversationViewController(configuration: configuration, individualLaunch: true)
        conversationVC.viewModel = vm
        navigationController?.pushViewController(conversationVC, animated: true)
    }

    func showReplyMessageView() {
        replyMessageView.constraint(
            withIdentifier: ConstraintIdentifier.replyMessageViewHeight
        )?
            .constant = Padding.ReplyMessageView.height
    }

    func hideReplyMessageView() {
        replyMessageView.constraint(
            withIdentifier: ConstraintIdentifier.replyMessageViewHeight
        )?
            .constant = 0
    }

    func scrollTo(message: KMChatMessageViewModel) {
        guard
            let metadata = message.metadata,
            let replyId = metadata[AL_MESSAGE_REPLY_KEY] as? String
        else {
            return
        }
        let messageService = KMCoreMessageService()
        let actualMessage = messageService.getKMCoreMessage(byKey: replyId).messageModel
        guard let indexPath = viewModel.getIndexpathFor(message: actualMessage)
        else {
            let controller = KMChatReplyController(messageKey: replyId, configuration: configuration)
            controller.modalPresentationStyle = .overCurrentContext
            present(controller, animated: true, completion: nil)
            return
        }
        tableView.scrollToRow(at: indexPath, at: .top, animated: true)
    }

    func quickReplySelected(
        index: Int,
        title: String,
        template: [[String: Any]],
        message: KMChatMessageViewModel,
        isButtonClickDisabled: Bool
    ) {
        print("\(title), \(index) quick reply button selected")
        sendNotification(withName: "QuickReplyButtonSelected", buttonName: title, buttonIndex: index, template: template, messageKey: message.identifier)

        guard !isButtonClickDisabled else { return }

        /// Get message to send
        guard index < template.count, index >= 0 else { return }
        let dict = template[index]
        let metadata = dict["replyMetadata"] as? [String: Any]
        let languageCode = dict["updateLanguage"] as? String
        /// Use metadata
        sendQuickReply(title, metadata: metadata, languageCode: languageCode)
        guard let conversationId = message.channelKey else {
            return
        }
        KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.richMessageClick, data: ["conversationId": conversationId.stringValue, "action": [:], "type": "quickreply"])
    }

    func richButtonSelected(index: Int,
                            title: String,
                            message: KMChatMessageViewModel,
                            isButtonClickDisabled: Bool) {
        guard let template = message.payloadFromMetadata() else { return }
        sendNotification(withName: "RichMessageButtonSelected", buttonName: title, buttonIndex: index, template: template, messageKey: message.identifier)

        guard !isButtonClickDisabled else {
            return
        }
        guard let payload = message.payloadFromMetadata()?[index],
              let action = payload["action"] as? [String: Any],
              let type = action["type"] as? String
        else {
            return
        }

        if let conversationId = message.channelKey {
            KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.richMessageClick, data: ["conversationId": conversationId.stringValue, "action": action, "type": type])
        }
        
        switch type {
            case "link":
                linkButtonSelected(action)
            case "submit":
                let ackMessage = action["message"] as? String ?? title
                submitButtonSelected(metadata: action, text: ackMessage)
            case "quickReply":
                let ackMessage = action["message"] as? String ?? title
                let languageCode = action["updateLanguage"] as? String
                sendQuickReply(ackMessage, metadata: payload["replyMetadata"] as? [String: Any], languageCode: languageCode)
            default:
                print("Do nothing")
        }
    }

    func messageButtonSelected(
        index: Int,
        title: String,
        message: KMChatMessageViewModel,
        isButtonClickDisabled: Bool
    ) {
        guard !isButtonClickDisabled,
              let selectedButton = message.payloadFromMetadata()?[index],
              let buttonTitle = selectedButton["name"] as? String,
              buttonTitle == title
        else {
            return
        }

        guard
            let type = selectedButton["type"] as? String,
            type == "link"
        else {
            /// Submit Button
            KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.richMessageClick, data: ["action": selectedButton, "type": "submit"])
            let text = selectedButton["replyText"] as? String ?? selectedButton["name"] as! String
            submitButtonSelected(metadata: message.metadata!, text: text)
            return
        }
        KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.richMessageClick, data: ["action": selectedButton, "type": "link"])
        linkButtonSelected(selectedButton)
    }

    func listTemplateSelected(element: KMListTemplate.Element?, defaultText: String?, action: KMListTemplate.Action?) {
        guard !configuration.disableRichMessageButtonAction else { return }
        let defaultText = element?.title
        guard let action = action, let type = action.type  else {
            KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.richMessageClick, data: ["conversationId": viewModel.channelKey?.stringValue ?? "Conversation ID not Present", "action": element ?? "Element not Present", "type": ""])
            print("Type not defined for action")
            return
        }

        KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.richMessageClick, data: ["conversationId": viewModel.channelKey?.stringValue ?? "Conversation ID not Present", "action": element ?? "Element not Present", "type": type])
        switch type {
        case ActionType.link.rawValue:
            guard let urlString = action.url, let url = URL(string: urlString), !configuration.restrictLinkNavigationOnListTemplateTap else { return }
            openLink(url)

        case ActionType.quickReply.rawValue:
            let text = action.text ?? defaultText
            guard let msg = text else { return }
            let languageCode = action.updateLanguage
            sendQuickReply(msg, metadata: nil, languageCode: languageCode)
        default:
            print("Action type is neither \"link\" nor \"quick_reply\"")
            var infoDict = [String: Any]()
            infoDict["action"] = action
            infoDict["userId"] = viewModel.contactId
            NotificationCenter.default.post(name: Notification.Name(rawValue: "ListTemplateSelected"), object: infoDict)
        }
    }

    func cardTemplateSelected(tag: Int, title: String, template: KMCardTemplate, message: KMChatMessageViewModel) {
        guard
            message.isMyMessage == false,
            configuration.disableRichMessageButtonAction == false
        else {
            return
        }

        guard
            let buttons = template.buttons, tag < buttons.count,
            let action = buttons[tag].action,
            let payload = action.payload
        else {
            print("\(tag) Button for this card is nil unexpectedly :: \(template)")
            return
        }
        KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.richMessageClick, data: ["action": action, "type": action.type])

        switch action.type {
        case CardTemplateActionType.link.rawValue:
            guard let urlString = payload.url, let url = URL(string: urlString) else { return }
            openLink(url)
        case CardTemplateActionType.submit.rawValue:
            var dict = [String: Any]()
            dict["formData"] = payload.formData?.dictionary
            dict["formAction"] = payload.formAction
            dict["requestType"] = payload.requestType
            submitButtonSelected(metadata: dict, text: payload.text ?? "")
        case CardTemplateActionType.quickReply.rawValue:
            let text = buttons[tag].action?.payload?.message ?? buttons[tag].name
            let languageCode = buttons[tag].action?.payload?.updateLanguage
            sendQuickReply(text, metadata: nil, languageCode: languageCode)
        default:
            /// Action not defined. Post notification outside.
            sendNotification(withName: "GenericRichCardButtonSelected", buttonName: title, buttonIndex: tag, template: message.payloadFromMetadata() ?? [], messageKey: message.identifier)
        }
    }

    @objc func dismissContact() {
        ALPushAssist().topViewController.dismiss(animated: true, completion: nil)
    }

    func openRichMessageImageView(imageUrl: URL) {
        let storyboard = UIStoryboard.name(storyboard: UIStoryboard.Storyboard.previewImage, bundle: Bundle.km)
        guard let nav = storyboard.instantiateInitialViewController() as? KMChatBaseNavigationViewController,
              let vc = nav.viewControllers.first as? KMChatPreviewImageViewController
        else {
            return
        }
        vc.configuration = configuration
        vc.viewModel = KMChatPreviewImageViewModel(imageUrl: imageUrl, localizedStringFileName: configuration.localizedStringFileName)
        UIViewController.topViewController()?.present(nav, animated: true, completion: nil)
    }

    func collectionViewOffsetFromIndex(_ index: Int) -> CGFloat {
        let value = contentOffsetDictionary[index]
        let horizontalOffset = CGFloat(value != nil ? value!.floatValue : 0)
        return horizontalOffset
    }

    private func showMoreBar() {
        moreBar.isHidden = false
        leftMoreBarConstraint?.constant = 0

        UIView.animate(withDuration: 0.5, delay: 0.0, options: .curveEaseInOut, animations: { [weak self] () in
            self?.view.layoutIfNeeded()
        }, completion: { [weak self] _ in

            guard let strongSelf = self else { return }

            strongSelf.view.bringSubviewToFront(strongSelf.moreBar)
            strongSelf.view.sendSubviewToBack(strongSelf.tableView)
        })
    }

    private func sendNotification(withName: String, buttonName: String, buttonIndex: Int, template: [[String: Any]], messageKey: String) {
        var infoDict = [String: Any]()
        infoDict["buttonName"] = buttonName
        infoDict["buttonIndex"] = buttonIndex
        infoDict["template"] = template
        infoDict["messageKey"] = messageKey
        infoDict["userId"] = viewModel.contactId
        NotificationCenter.default.post(name: Notification.Name(rawValue: withName), object: infoDict)
    }

    private func hideMoreBar() {
        if leftMoreBarConstraint?.constant == 0 {
            leftMoreBarConstraint?.constant = 56

            UIView.animate(withDuration: 0.5, delay: 0.0, options: .curveEaseInOut, animations: { [weak self] () in
                self?.view.layoutIfNeeded()
            }, completion: { [weak self] _ in
                self?.moreBar.isHidden = true
            })
        }
    }

    func showParticipantListChat() {
        guard let channelKey = viewModel.channelKey else { return }
        let storyboard = UIStoryboard.name(storyboard: UIStoryboard.Storyboard.createGroupChat, bundle: Bundle.km)
        if let vc = storyboard.instantiateViewController(withIdentifier: "KMChatCreateGroupViewController") as? KMChatCreateGroupViewController {
            vc.configuration = configuration
            vc.setCurrentGroupSelected(
                groupId: channelKey,
                groupProfile: viewModel.groupProfileImgUrl(),
                delegate: self
            )
            vc.addContactMode = .existingChat
            navigationController?.pushViewController(vc, animated: true)
        }
    }

    private func configurePropertiesWith(configuration: KMChatConfiguration) {
        isGroupDetailActionEnabled = configuration.isTapOnNavigationBarEnabled
        isProfileTapActionEnabled = configuration.isProfileTapActionEnabled
    }

    open func sendQuickReply(_ text: String, metadata: [String: Any]?, languageCode _: String?) {
        var customMetadata = metadata ?? [String: Any]()

        guard let messageMetadata = configuration.messageMetadata as? [String: Any] else {
            viewModel.send(message: text, metadata: customMetadata)
            return
        }
        customMetadata.merge(messageMetadata) { $1 }
        viewModel.send(message: text, metadata: customMetadata)
    }

    private func postRequestUsing(url: URL, data: Data) -> URLRequest? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 600
        request.httpMethod = "POST"
        request.httpBody = data
        let contentLength = String(format: "%lu", UInt(data.count))
        request.setValue(contentLength, forHTTPHeaderField: "Content-Length")
        return request
    }

    private func requestHandler(_ request: URLRequest, _ completion: @escaping (_ data: Data?, _ response: URLResponse?, _ error: Error?) -> Void) {
        let task = URLSession.shared.dataTask(with: request) {
            data, response, error in
            print("Response is \(String(describing: response)) and error is \(String(describing: error))")
            completion(data, response, error)
        }
        task.resume()
    }

    private func openLink(_ url: URL) {
        UIApplication.sharedUIApplication()?.open(url)
    }

    private func linkButtonSelected(_ selectedButton: [String: Any]) {
        guard
            let urlString = selectedButton["url"] as? String,
            let url = URL(string: urlString)
        else {
            return
        }
        openLink(url)
    }

    private func submitButtonResponse(request: URLRequest) {
        activityIndicator.startAnimating()
        let group = DispatchGroup()
        group.enter()
        var responseData: String?
        var responseUrl: URL?
        requestHandler(request) { dat, response, error in
            guard error == nil, let data = dat, let url = response?.url else {
                print("Error while making submit button request: \(error?.localizedDescription ?? "")")
                group.leave()
                return
            }
            responseData = String(data: data, encoding: .utf8)
            responseUrl = url
            group.leave()
        }
        group.notify(queue: .main) {
            self.activityIndicator.stopAnimating()
            guard self.configuration.pushWebviewWithFormActionResponse else {return}
            guard let data = responseData, let url = responseUrl else {
                return
            }
            let vc = KMChatWebViewController(htmlString: data, url: url, title: "")
            self.navigationController?.pushViewController(vc, animated: true)
        }
    }

    /// For templateId 3, formData is a string.
    /// But for templateId 11, formData is a dictionary.
    private func submitButtonSelected(metadata: [String: Any], text: String) {
        guard isConversationResolvedAndReplyEnabled() else { return }
        guard
            let urlString = metadata["formAction"] as? String,
            let url = URL(string: urlString)
        else {
            viewModel.send(message: text, metadata: nil)
            return
        }
        var request: URLRequest!
        if let formData = metadata["formData"] as? String {
            guard
                let data = formData.data(using: .utf8),
                let urlRequest = postRequestUsing(url: url, data: data)
            else { return }
            request = urlRequest
        } else if let formData = metadata["formData"] as? [String: Any] {
            guard
                let data = ALUtilityClass.generateJsonString(from: formData)?.data(using: .utf8),
                let urlRequest = postRequestUsing(url: url, data: data)
            else { return }
            request = urlRequest
        } else {
            return
        }
        viewModel.send(message: text, metadata: nil)
        if let type = metadata["requestType"] as? String, type == "json" {
            let contentType = "application/json"
            request.addValue(contentType, forHTTPHeaderField: "Content-Type")
            requestHandler(request) { _, _, _ in }
        } else {
            let contentType = "application/x-www-form-urlencoded"
            request.addValue(contentType, forHTTPHeaderField: "Content-Type")
            submitButtonResponse(request: request)
        }
    }

    func formSubmitButtonSelected(formSubmitData: FormDataSubmit?, messageModel: KMChatMessageViewModel, isButtonClickDisabled: Bool) {
        guard isConversationResolvedAndReplyEnabled() else { return }
        guard let formData = formSubmitData else {
            print("Invalid form data for submit")
            return
        }

        guard !isButtonClickDisabled,
              let formTemplate = messageModel.formTemplate()
        else {
            return
        }
        var postFormData = [String: Any]()
        var requestType: String?
        var formAction: String?
        var message: String?
        var isFormDataReplytoChat = false
        var actionMessageMetaData = [String: String]()

        for element in formTemplate.elements {
            if element.contentType == .hidden,
               let elementData = element.data,
               let hiddenName = elementData.name,
               let hiddenValue = elementData.value {
                postFormData[hiddenName] = hiddenValue
            } else if element.contentType == .hidden,
                      let hiddenName = element.name,
                      let hiddenValue = element.value {
                postFormData[hiddenName] = hiddenValue
            }

            if element.contentType == .submit,
               let elementData = element.data,
               let action = elementData.action {
                if let formTemplateRequest = action.requestType {
                    requestType = formTemplateRequest
                }

                if let formTemplateAction = action.formAction {
                    formAction = formTemplateAction
                }
                if let formTemplateMessage = action.message {
                    message = formTemplateMessage
                }
                if let formTemplatePostFormDataAsMessage = action.postFormDataAsMessage, formTemplatePostFormDataAsMessage == "true" {
                    isFormDataReplytoChat = true
                }
                
                if let metadata = action.metadata {
                    actionMessageMetaData = metadata
                }
            }
            
            if element.contentType == .submit, element.data == nil {
                
                if let formTemplateRequest = element.requestType {
                    requestType = formTemplateRequest
                }
                if let formTemplateAction = element.formAction {
                    formAction = formTemplateAction
                }
                if let formTemplateMessage = element.message {
                    message = formTemplateMessage
                }
                if let formTemplatePostFormDataAsMessage = element.postBackToKommunicate, formTemplatePostFormDataAsMessage {
                    isFormDataReplytoChat = true
                }
                
                if let metadata = element.metadata {
                    actionMessageMetaData = metadata
                }
            }
        }

        let viewModelItems = formTemplate.viewModeItems

        for (pos, text) in formData.textFields {
            let element = viewModelItems[pos]
            switch element.type {
            case .text:
                if let textModel = element as? FormViewModelTextItem {
                    postFormData[textModel.label] = text
                }
            case .textarea:
                if let textModel = element as? FormViewModelTextAreaItem {
                    postFormData[textModel.title] = text
                }
            case .password:
                if let passwordModel = element as? FormViewModelPasswordItem {
                    postFormData[passwordModel.label] = text
                }
            default:
                break
            }
        }
        
        for (pos, text) in formData.textViews {
            let element = viewModelItems[pos]
            switch element.type {
            case .text:
                if let textModel = element as? FormViewModelTextItem {
                    postFormData[textModel.label] = text
                }
            case .textarea:
                if let textModel = element as? FormViewModelTextAreaItem {
                    postFormData[textModel.title] = text
                }
            case .password:
                if let passwordModel = element as? FormViewModelPasswordItem {
                    postFormData[passwordModel.label] = text
                }
            default:
                break
            }
        }

        for (section, pos) in formData.singleSelectFields {
            guard let singleSelectModel = viewModelItems[section] as? FormViewModelSingleselectItem else {
                return
            }
            let value = singleSelectModel.options[pos].value
            postFormData[singleSelectModel.name] = value
        }

        for (section, pos) in formData.multiSelectFields {
            guard let multiSelect = viewModelItems[section] as? FormViewModelMultiselectItem else {
                return
            }
            var selectedArray = [String]()
            for selectedPos in pos {
                guard let value = multiSelect.options[selectedPos].value else {
                    continue
                }
                selectedArray.append(value)
            }

            postFormData[multiSelect.name] = selectedArray
        }

        for (position, timeInMillSecs) in formData.dateFields {
            let element = viewModelItems[position]
            switch element.type {
            case .time:
                if let formViewModelTimeItem = element as? FormViewModelTimeItem {
                    let formattedDate = Date.formatedDate(formateString: Date.Formates.DateTimeForForm.timeFormat, timeInMillSecs: timeInMillSecs)
                    postFormData[formViewModelTimeItem.label] = String(formattedDate)
                }
            case .date:
                if let formViewModelDateItem = element as? FormViewModelDateItem {
                    let formattedDate = Date.formatedDate(formateString: Date.Formates.DateTimeForForm.dateFormat, timeInMillSecs: timeInMillSecs)
                    postFormData[formViewModelDateItem.label] = String(formattedDate)
                }
            case .dateTimeLocal:
                if let formViewModelDateTimeLocalItem = element as? FormViewModelDateTimeLocalItem {
                    let formattedDate = Date.formatedDate(formateString: Date.Formates.DateTimeForForm.dateTimeFormat, timeInMillSecs: timeInMillSecs)
                    postFormData[formViewModelDateTimeLocalItem.label] = String(formattedDate)
                }
            default:
                break
            }
        }
        
        for (position, option) in formData.dropDownFields {
            let element = viewModelItems[position]
            if let dropdownModel = element as? FormViewModelDropdownItem {
                postFormData[dropdownModel.name] = option.text // Access the `text` property
            }
        }

        var formJsonData = [String: Any]()
        formJsonData["formData"] = postFormData

        guard var chatContextData = getUpdateMessageMetadata(with: formJsonData) else {
            print("Failed to convert the chat context data to json")
            return
        }
        
        if !actionMessageMetaData.isEmpty {
            chatContextData.merge(actionMessageMetaData, uniquingKeysWith: {$1})
        }

        if isFormDataReplytoChat {
            sendPostSubmittedFormDataAsMessage(message: message, messageModel: messageModel, postFormData: postFormData, chatContextData: chatContextData)

        } else if let messageString = message {
            viewModel.send(message: messageString, metadata: chatContextData)
        }
            
        guard let urlString = formAction,
            let url = URL(string: urlString)
        else {
            print("URL for posting is not valid")
            return
        }
        var request: URLRequest!
        guard let jsonData = try? JSONSerialization.data(withJSONObject: postFormData),
              let jsonString = String(data: jsonData, encoding: .utf8),
              let data = jsonString.data(using: .utf8),
              let urlRequest = postRequestUsing(url: url, data: data)
        else { return }

        request = urlRequest
        if requestType == "json" {
            let contentType = "application/json"
            request.addValue(contentType, forHTTPHeaderField: "Content-Type")
            requestHandler(request) { _, _, _ in }
        } else {
            let contentType = "application/x-www-form-urlencoded"
            request.addValue(contentType, forHTTPHeaderField: "Content-Type")
            submitButtonResponse(request: request)
        }
    }

    // Send Post Submitted Form Data As A Message
    func sendPostSubmittedFormDataAsMessage(message: String?, messageModel: KMChatMessageViewModel, postFormData: [String: Any], chatContextData: [String: Any]!) {
        guard let formTemplate = messageModel.formTemplate()
        else {
            print("Failed to get formtemplate")
            return
        }
        let viewModelItems = formTemplate.viewModeItems

        var postBackMessageString = ""

        if let messageString = message {
            postBackMessageString.append("\(messageString)\n")
        }
        for item in viewModelItems {
            switch item.type {
            case .text:
                if let textModelItem = item as? FormViewModelTextItem {
                    postBackMessageString.append("\(textModelItem.label) : \(postFormData[textModelItem.label] ?? "")\n")
                }
            case .password:
                if let passwordItemModel = item as? FormViewModelPasswordItem {
                    postBackMessageString.append("\(passwordItemModel.label) : \(postFormData[passwordItemModel.label] ?? "")\n")
                }
            case.textarea:
                if let textAreaModelItem = item as? FormViewModelTextAreaItem {
                    postBackMessageString.append("\(textAreaModelItem.title) : \(postFormData[textAreaModelItem.title] ?? "")\n")
                }
            case .singleselect:
                if let singleSelectionItemModel = item as? FormViewModelSingleselectItem {
                    postBackMessageString.append("\(singleSelectionItemModel.name) : \(postFormData[singleSelectionItemModel.name] ?? "")\n")
                }
            case .multiselect:
                if let multiSelectionItemModel = item as? FormViewModelMultiselectItem {
                    var multiSelectString: String
                    if let multiSelectionSelectedItemArray = postFormData[multiSelectionItemModel.name] as? [String], !multiSelectionSelectedItemArray.isEmpty {
                        multiSelectString = multiSelectionSelectedItemArray.joined(separator: ", ")

                        postBackMessageString.append("\(multiSelectionItemModel.name) : \(multiSelectString) \n")

                    } else {
                        postBackMessageString.append("\(multiSelectionItemModel.name) : \n")
                    }
                }
            case .time:
                if let timeItemModel = item as? FormViewModelTimeItem {
                    postBackMessageString.append("\(timeItemModel.label) : \(postFormData[timeItemModel.label] ?? "")\n")
                }
            case .date:
                if let dateItemModel = item as? FormViewModelDateItem {
                    postBackMessageString.append("\(dateItemModel.label) : \(postFormData[dateItemModel.label] ?? "")\n")
                }
            case .dateTimeLocal:
                if let dateTimeLocalItemModel = item as? FormViewModelDateTimeLocalItem {
                    if postFormData[dateTimeLocalItemModel.label] != nil {
                        postBackMessageString.append("\(dateTimeLocalItemModel.label) : \(postFormData[dateTimeLocalItemModel.label] ?? "")\n")

                    } else {
                        postBackMessageString.append("\(dateTimeLocalItemModel.label) : \n")
                    }
                }
            case .dropdown:
                if let dropdownModel = item as? FormViewModelDropdownItem {
                    postBackMessageString.append("\(dropdownModel.name) : \(postFormData[dropdownModel.name] ?? "")\n")
                }
            }
        }
        for element in formTemplate.elements {
            if element.contentType == .hidden,
               let elementData = element.data,
               let hiddenName = elementData.name {
                postBackMessageString.append("\(hiddenName) : \(postFormData[hiddenName] ?? "")\n")
                break
            }
        }

        viewModel.send(message: postBackMessageString, metadata: chatContextData)
    }

    func getUpdateMessageMetadata(with info: [String: Any]) -> [String: Any]? {
        var metadata = [String: Any]()
        var formJsonData = info
       
        do {
            // merge the messsage metadata if it exists
            if let messageMeta = configuration.messageMetadata as? [String: Any],
               let jsonData = messageMeta["KM_CHAT_CONTEXT"] as? String, !jsonData.isEmpty,
               let data = jsonData.data(using: .utf8),
               let chatContextData = try JSONSerialization.jsonObject(with: data, options: JSONSerialization.ReadingOptions.allowFragments) as? [String: Any] {
                formJsonData.merge(chatContextData, uniquingKeysWith: {$1})
            }
            
            let messageInfoData = try JSONSerialization
                .data(withJSONObject: formJsonData, options: .prettyPrinted)
            let messageInfoString = String(data: messageInfoData, encoding: .utf8) ?? ""
            metadata["KM_CHAT_CONTEXT"] = messageInfoString

        } catch {
            print("Failed to convert json ")
        }
        return metadata
    }

    func json(from object: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: []) else {
            return nil
        }
        return String(data: data, encoding: String.Encoding.utf8)
    }

    func setRichMessageKitTheme() {
        let appSettingsUserDefaults = KMChatAppSettingsUserDefaults()
        let sentMessageBackgroundColor = appSettingsUserDefaults.getSentMessageBackgroundColor()
        let receivedMessageBackgroundColor = appSettingsUserDefaults.getReceivedMessageBackgroundColor()

        ImageBubbleTheme.sentMessage.bubble.color = sentMessageBackgroundColor
        ImageBubbleTheme.sentMessage.bubble.cornerRadius = KMChatMessageStyle.sentBubble.cornerRadius
        ImageBubbleTheme.receivedMessage.bubble.color = receivedMessageBackgroundColor
        ImageBubbleTheme.receivedMessage.bubble.cornerRadius = KMChatMessageStyle.receivedBubble.cornerRadius

        MessageTheme.sentMessage.message = KMChatMessageStyle.sentMessage
        MessageTheme.sentMessage.bubble.color = sentMessageBackgroundColor
        MessageTheme.sentMessage.bubble.cornerRadius = KMChatMessageStyle.sentBubble.cornerRadius
        MessageTheme.receivedMessage.message = KMChatMessageStyle.receivedMessage
        MessageTheme.receivedMessage.bubble.color = receivedMessageBackgroundColor
        MessageTheme.receivedMessage.bubble.cornerRadius = KMChatMessageStyle.receivedBubble.cornerRadius

        MessageTheme.receivedMessage.displayName = KMChatMessageStyle.displayName
        MessageTheme.receivedMessage.time = KMChatMessageStyle.time
        MessageTheme.sentMessage.time = KMChatMessageStyle.time
        setSentMessageStatus()

        /// Rich Message button primary color
        KMChatRichMessageStyle.primaryColor = appSettingsUserDefaults.getButtonPrimaryColor()
        
        RMCellConfiguration.hideSenderName = KMCellConfiguration.hideSenderName
    }

    func setSentMessageStatus() {
        let messageStatus = KMChatMessageStyle.messageStatus
        for (status, icon) in messageStatus.statusIcons {
            setStatus(statusIcon: icon, status: status)
        }
    }

    func setStatus(statusIcon: KMChatMessageStyle.StatusIcon, status: KMChatMessageStatus) {
        switch statusIcon {
        case let .templateImageWithTint(image, tintColor):
            MessageTheme.messageStatus.set(icon: .templateImageWithTint(image: image, tintColor: tintColor), for: status)
        case let .normalImage(image):
            MessageTheme.messageStatus.set(icon: .normalImage(image: image), for: status)
        case .none:
            MessageTheme.messageStatus.set(icon: .none, for: status)
        }
    }

    func reloadIfFormMessage(message: KMChatMessageModel, indexPath: IndexPath) {
        guard message.messageType == .form else { return }
        updateMessageAt(indexPath: indexPath)
    }

    func showDatePickerController(delegate: KMChatDatePickerButtonClickProtocol,
                                  identifier: String,
                                  position: Int,
                                  datePickerMode: UIDatePicker.Mode,
                                  localizedStringFileName: String) {
        let datePickerVC = KMChatFormDatePickerViewController(delegate: delegate,
                                                           messageKey: identifier,
                                                           position: position,
                                                           datePickerMode: datePickerMode,
                                                           localizedStringFileName: localizedStringFileName)
        datePickerVC.modalPresentationStyle = .overCurrentContext
        present(datePickerVC, animated: true, completion: nil)
    }

    private func showAlertForApplicationSettings(title: String, message: String) {
        let alertController = UIAlertController(title: title, message: message, preferredStyle: .alert)
        let settingsTitle = localizedString(forKey: "Settings", withDefaultValue: SystemMessage.LabelName.Settings, fileName: localizedStringFileName)
        let settingsAction = UIAlertAction(title: settingsTitle, style: .default) { _ in
            guard let settingsUrl = URL(string: UIApplication.openSettingsURLString) else {
                return
            }
            if let application = UIApplication.sharedUIApplication(), application.canOpenURL(settingsUrl) {
                application.open(settingsUrl, completionHandler: nil)
            }
        }
        alertController.addAction(settingsAction)
        let cancelTitle = localizedString(forKey: "Cancel", withDefaultValue: SystemMessage.LabelName.Cancel, fileName: localizedStringFileName)
        let cancelAction = UIAlertAction(title: cancelTitle, style: .default, handler: nil)
        alertController.addAction(cancelAction)
        present(alertController, animated: true, completion: nil)
    }
}

extension KMChatConversationViewController: KMVoiceModeControllerDelegate {
    func voiceModeController(_ controller: KMVoiceModeController, didChange state: KMVoiceModeController.State) {
        voiceModeView.setState(state)
    }

    func voiceModeController(_ controller: KMVoiceModeController, didProduceTranscript transcript: String) -> Bool {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        guard !isMessagingRestrictedForVoiceMode else {
            closeVoiceMode()
            return false
        }

        let didSend = viewModel.trySend(
            message: text,
            isOpenGroup: viewModel.isOpenGroup,
            metadata: configuration.messageMetadata
        )
        if didSend {
            isJustSent = true
        }
        return didSend
    }

    func voiceModeController(_ controller: KMVoiceModeController, didFail error: Error) {
        NSLog("Voice mode error: %@", error.localizedDescription)
        voiceModeView.setState(.error)
    }
}

extension KMChatConversationViewController: KMChatConversationViewModelDelegate {

    public func shouldSendMessage(_ message: String) -> Bool {
        return isMessageAllowedByProfanityFilter(message)
    }
    
    public func isEmailSentForUpdatingUser(status: Bool) {
        if status {
            collectEmailOnAwayMode = false
            awayModeEmailUpdated()
        } else {
            showInvalidEmail()
        }
    }
    
    public func emailUpdatedForUser() {
        collectEmailOnAwayMode = false
        awayModeEmailUpdatedSuccesfully()
    }
    
    public func showInvalidReplyAlert(kmField: KMField) {
        
        guard let validation = kmField.validation else {
            return
        }
        
        let title = localizedString(forKey: "InvalidReply", withDefaultValue: SystemMessage.Warning.InvalidReply, fileName: localizedStringFileName)
        let message = validation["errorText"]
        let okButtonTitle = localizedString(forKey: "OkMessage", withDefaultValue: SystemMessage.ButtonName.ok, fileName: localizedStringFileName)
        let alert = UIAlertController(
            title: title,
            message: message,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(
            title: okButtonTitle,
            style: .cancel,
            handler: nil
        ))
        self.present(alert, animated: true, completion: nil)
    }
    
    @objc open func loadingStarted() {
        activityIndicator.startAnimating()
    }
    
    @objc open func checkRestrictedMesssaging() {
        let checkForRestricted = checkRestriceted()
        isChatBarResticted = checkForRestricted
    }
    
    @objc open func checkRestriceted() -> Bool {
        let channelKey = viewModel.channelKey
        let channelService = KMCoreChannelService()
        let channel = channelService.getChannelByKey(channelKey)
        
        if KMCoreUserDefaultsHandler.isTeamModeEnabled(), let teamID = KMCoreUserDefaultsHandler.getAssignedTeamIds(), let teamIDArray = teamID as? [String], let newTeamID = channel?.metadata["KM_TEAM_ID"] as? String, !teamIDArray.contains(newTeamID) {
            chatBar.textView.text = localizedString(
                forKey: "ConversationRestrictedMessage",
                withDefaultValue: "You are restricted to type or send any message as you are no longer part of this conversation.",
                fileName: configuration.localizedStringFileName
            )
            return true
        }
        
        if isZendeskConversation(channel: channel) {
            chatBar.textView.text = localizedString(
                forKey: "ZendeskConversationInfoMessage",
                withDefaultValue: "This chat is integrated with Zendesk Zopim. Please use Zendesk dashboard to respond and communicate with the users.",
                fileName: configuration.localizedStringFileName
            )
            return true
        }
        
        let whatsappSource = ["WHATSAPPCLOUDAPI", "WHATSAPPTWILIO", "WHATSAPPDIALOG360"]
        if let platformSource = channel?.platformSource,
           whatsappSource.contains(platformSource),
           let lastMessageTime = viewModel.getLastReceivedMessage()?.createdAtTime,
           Double(truncating: lastMessageTime) <= twentyFourHoursAgoTimeStamp() {
            chatBar.textView.text = localizedString(
                forKey: "TemplateMessageRestrictionInfo",
                withDefaultValue: "The last message received from this contact was over 24 hours ago. To send Template message, go to the dashboard.",
                fileName: configuration.localizedStringFileName
            )
            return true
        } else {
            return false
        }
    }
    
    private func isZendeskConversation(channel: KMCoreChannel?) -> Bool {
        guard let channel = channel,
              let channelMetaData = channel.metadata,
              let conversationInfoString = channelMetaData["conversationMetadata"] as? String,
              let data = conversationInfoString.data(using: .utf8)
        else {
            return false
        }
        
        do {
            let conversationInfoDict = try JSONSerialization.jsonObject(with: data, options: .mutableContainers) as? [String: AnyObject]
            return (conversationInfoDict?["source"] as? String) == "zopim" ? true : false
        } catch {
            print("\(#file) \(#line) Parsing failed while checking for zendesk conversation")
        }
        
        return false
        
    }
    
    @objc open func twentyFourHoursAgoTimeStamp() -> Double {
        let currentDate = Date()
        let twentyFourHoursAgo = currentDate.addingTimeInterval(-24 * 60 * 60)
        return twentyFourHoursAgo.timeIntervalSince1970 * 1000
    }

    @objc open func loadingFinished(error _: Error?) {
        activityIndicator.stopAnimating()
        let oldSectionCount = tableView.numberOfSections
        tableView.reloadData()
        if isVoiceModeActive, voiceModeLaunchTime > 0 {
            speakLaunchWelcomeMessageIfAvailable()
        }
        let newSectionCount = tableView.numberOfSections
        if newSectionCount > oldSectionCount {
            let offset = newSectionCount - oldSectionCount - 1
            tableView.scrollToRow(at: IndexPath(row: 0, section: offset), at: .none, animated: false)
        }
        if KMCoreSettings.isAgentAppConfigurationEnabled() {
            let checkForRestricted = checkRestriceted()
            if isChatBarResticted != checkForRestricted {
                isChatBarResticted = checkForRestricted
            }
        }
        print("loading finished")
        DispatchQueue.main.async {
            if self.viewModel.isFirstTime {
                self.tableView.scrollToBottom(animated: false)
                self.viewModel.isFirstTime = false
            }
        }
        guard !viewModel.isOpenGroup else { return }
        viewModel.markConversationRead()
        if let channelKey = viewModel.channelKey {
            KMChatCustomEventHandler.shared.publish(triggeredEvent: KMCustomEvent.currentOpenedConversation, data: ["conversationId": Int(truncating: channelKey)])
        }
    }

    public func messageUpdated() {
        if activityIndicator.isAnimating {
            activityIndicator.stopAnimating()
        }
        tableView.reloadData()
        if isVoiceModeActive, voiceModeLaunchTime > 0 {
            speakLaunchWelcomeMessageIfAvailable()
        }
    }

    public func updateMessageAt(indexPath: IndexPath) {
        DispatchQueue.main.async {
            guard indexPath.section < self.tableView.numberOfSections else {
                print("Message(section) can't be updated due to incorrect index")
                return
            }
            self.tableView.reloadSections(IndexSet(integer: indexPath.section), with: .none)
            let message = self.viewModel.messageModels[indexPath.section]
            if UserDefaults.standard.bool(forKey: SuggestedReplyView.hidePostCTA),
               message.isMyMessage {
                self.deleteProcessedMessages(index: indexPath.section)
            }
        }
    }
    
    func deleteProcessedMessages(index: Int) {
        
        for messageIndex in stride(from: index-1, to: -1, by: -1) {
            let message = viewModel.messageModels[messageIndex]
            
            guard !message.isMyMessage else {
                return
            }
            
            if message.isSuggestedReply() &&
                containsOnlyNormalButton(message: message) {
                viewModel.messageModels.remove(at: messageIndex)
                viewModel.alMessages.remove(at: messageIndex)
                tableView.deleteSections([messageIndex], with: .automatic)
            }
        }
        moveTableViewToBottom(indexPath: IndexPath(row: 0, section: tableView.numberOfSections - 1))
    }
    
    func reloadProcessedMessages(index: Int) {
        
        for messageIndex in stride(from: index-1, to: -1, by: -1) {
            let message = viewModel.messageModels[messageIndex]
            
            guard !message.isMyMessage else {
                return
            }
            
            if message.isSuggestedReply() {
                tableView.reloadSections([messageIndex], with: .automatic)
            }
            if message.messageType == .form, KMHidePostCTAForm.shared.enabledHidePostCTAForm {
                tableView.reloadSections([messageIndex], with: .automatic)
            }
            if message.messageType == .form, KMHidePostCTAForm.shared.disableSelectionAfterSubmision {
                tableView.reloadSections([messageIndex], with: .automatic)
            }
        }
        moveTableViewToBottom(indexPath: IndexPath(row: 0, section: tableView.numberOfSections - 1))
    }
    
    func containsOnlyNormalButton(message: KMChatMessageModel) -> Bool {
        
        guard message.message == nil else {
            return false
        }
        
        var buttons = message.linkOrSubmitButton()?.suggestion
        if let buttons = buttons {
            for button in buttons {
                if button.type == .link ||
                    button.type == .submit {
                    return false
                }
            }
        }
        
        buttons = message.allButtons()?.suggestion
        if let buttons = buttons {
            for button in buttons {
                if button.type == .link ||
                    button.type == .submit {
                    return false
                }
            }
        }
        
        return true
    }

    // This is a temporary workaround for the issue that messages are not scrolling to bottom when opened from notification
    // This issue is happening because table view has different cells of different heights so it cannot go to the bottom of cell when using function scrollToBottom
    // And thats why when we check whether last cell is visible or not, it gives false result since the last cell is sometimes not fully visible.
    // This is a known apple bug and has a thread in stackoverflow: https://stackoverflow.com/questions/25686490/ios-8-auto-cell-height-cant-scroll-to-last-row
    public func moveTableViewToBottom(indexPath: IndexPath) {
        guard indexPath.section >= 0 else { return }

        let sectionCount = tableView.numberOfSections
        if indexPath.section < sectionCount {
            tableView.scrollToRow(at: indexPath, at: .bottom, animated: false)
        }
    }
    
    public func updateChatbarText(text: String) {
        chatBar.setDefaultText(text)
    }

    func updateTableView() {
        let oldCount = tableView.numberOfSections
        let newCount = viewModel.numberOfSections()
        
        guard newCount >= oldCount else {
            DispatchQueue.main.async {
                self.tableView.reloadData()
            }
            print("😱 TableView has more sections than viewModel! Reloading data. 😱")
            return
        }
        
        guard newCount > oldCount else { return } // Prevents empty index set crash

        let indexSet = IndexSet(integersIn: oldCount..<newCount) // Safe range

        self.tableView.performBatchUpdates({
            self.tableView.insertSections(indexSet, with: .automatic)
        }, completion: { _ in
            print("✅ Successfully inserted sections: \(indexSet)")
        })
    }

    @objc open func newFormMessageAdded() {
        let indexPath = IndexPath(row: 0, section: viewModel.messageModels.count - 1)
        if let lastMessage = viewModel.messageModels.last {
            processFormTemplate(for: lastMessage)
            reloadIfFormMessage(message: lastMessage, indexPath: indexPath)
        }
    }
    
    func processFormTemplate(for message: KMChatMessageModel) {
        let key = message.identifier
        guard let elements = message.formTemplate()?.elements else { return }

        var formData = FormDataSubmit()
        var index = 0
        for (_, element) in elements.enumerated() {
            /// We skip indexes for hidden and submit elements in the UI form.
            if element.type == "hidden" || element.type == "submit" {
                continue
            }
            processElement(element, at: index, formData: &formData)
            index += 1
        }

        KMChatFormDataCache.shared.set(formData, for: key)
    }

    func processElement(_ element: KMFormTemplate.Element, at elementIndex: Int, formData: inout FormDataSubmit) {
        let elementType = element.type
        
        if let details = element.data, let options = details.options {
            switch elementType {
            case "radio":
                processRadioElement(options, at: elementIndex, formData: &formData)
            case "checkbox":
                processCheckboxElement(options, at: elementIndex, formData: &formData)
            default:
                break
            }
        } else if let options = element.options {
            switch elementType {
            case "radio":
                processRadioElement(options, at: elementIndex, formData: &formData)
            case "checkbox":
                processCheckboxElement(options, at: elementIndex, formData: &formData)
            default:
                break
            }
        }
    }

    func processRadioElement(_ options: [KMFormTemplate.Option], at elementIndex: Int, formData: inout FormDataSubmit) {
        for (optionIndex, option) in options.enumerated() {
            if let selected = option.selected, selected {
                if option.value != nil {
                    formData.singleSelectFields[elementIndex] = optionIndex
                }
            }
        }
    }

    func processCheckboxElement(_ options: [KMFormTemplate.Option], at elementIndex: Int, formData: inout FormDataSubmit) {
        var selectedOptionIndices: [Int] = []

        for (optionIndex, option) in options.enumerated() {
            if let selected = option.selected, selected {
                selectedOptionIndices.append(optionIndex)
            }
        }

        if !selectedOptionIndices.isEmpty {
            formData.multiSelectFields[elementIndex] = selectedOptionIndices
        }
    }

    @objc open func newMessagesAdded() {
        let oldSectionCount = tableView.numberOfSections
        let lastSectionBeforeUpdate = oldSectionCount - 1
        updateTableView()

        if isVoiceModeActive {
            let newMessageCount = viewModel.messageModels.count
            if oldSectionCount < newMessageCount {
                for message in viewModel.messageModels[oldSectionCount..<newMessageCount] {
                    handleVoiceBotMessage(message)
                }
            }
        }

        // Check if current user is removed from the group
        isChannelLeft()

        guard viewModel.messageModels.count > 0 else { return }
        
        let lastSection = viewModel.messageModels.count - 1
        let indexPath = IndexPath(row: 0, section: lastSection)

        if isViewLoadedFromTappingOnNotification {
            if let lastMessage = viewModel.messageModels.last {
                reloadIfFormMessage(message: lastMessage, indexPath: indexPath)
            }
            moveTableViewToBottom(indexPath: indexPath)
            isViewLoadedFromTappingOnNotification = false
        } else if tableView.isCellVisible(section: max(0, lastSectionBeforeUpdate), row: 0) {
            moveTableViewToBottom(indexPath: indexPath)
        } else if viewModel.messageModels.count > 1 &&
                  !tableView.isCellVisible(section: max(0, viewModel.messageModels.count - 2), row: 0) {
            // Ensure the function is called before a message is added.
            // If the message is visible on screen, don't show the unread button.
            unreadScrollButton.isHidden = false
        }

        guard isViewLoaded, view.window != nil, !viewModel.isOpenGroup else { return }

        viewModel.markConversationRead()

        if let lastKMCoreMessage = viewModel.alMessages.last?.autoSuggestionData,
           let data = convertToDictionary(text: lastKMCoreMessage),
           let placeholderValue = data["placeholder"] as? String {
            chatBar.placeHolder.text = placeholderValue
        } else if let lastMessage = viewModel.messageModels.last,
                  let placeholder = lastMessage.getKmField()?.placeholder {
            chatBar.placeHolder.text = placeholder
        }
    }

    public func messageSent(at indexPath: IndexPath) {
        NSLog("current indexpath: %i and tableview section %i", indexPath.section, tableView.numberOfSections)
        guard indexPath.section >= tableView.numberOfSections else {
            NSLog("rejected indexpath: %i and tableview and section %i", indexPath.section, tableView.numberOfSections)
            return
        }
        tableView.beginUpdates()
        tableView.insertSections(IndexSet(integer: indexPath.section), with: .automatic)
        tableView.endUpdates()
        if UserDefaults.standard.bool(forKey: SuggestedReplyView.hidePostCTA) {
            reloadProcessedMessages(index: indexPath.section)
        }
        if KMHidePostCTAForm.shared.enabledHidePostCTAForm {
            reloadProcessedMessages(index: indexPath.section)
        }
        if KMHidePostCTAForm.shared.disableSelectionAfterSubmision {
            reloadProcessedMessages(index: indexPath.section)
        }
        moveTableViewToBottom(indexPath: indexPath)
        if collectEmailOnAwayMode {
            showEmailCollectionUI()
        }
    }

    public func updateDisplay(contact: ALContact?, channel: KMCoreChannel?) {
        let profile = viewModel.conversationProfileFrom(contact: contact, channel: channel)
        navigationBar.updateView(profile: profile)
        configureNavigationBarButtonsForIOS26()
    }

    // Call this if the last message is not fully visible.
    // This happens when chatbar's header height increases later on.
    public func showLastMessage() {
        if tableView.isCellVisible(section: viewModel.messageModels.count - 2, row: 0) {
            let indexPath = IndexPath(row: 0, section: viewModel.messageModels.count - 1)
            moveTableViewToBottom(indexPath: indexPath)
        }
    }

    func rightNavbarButton() -> UIBarButtonItem? {
        guard !configuration.hideRightNavBarButtonForConversationView else {
            return nil
        }
        var button: UIBarButtonItem

        let notificationSelector = #selector(KMChatConversationViewController.sendRightNavBarButtonSelectionNotification(_:))

        var selector = notificationSelector
                
        if configuration.rightNavBarSystemIconForConversationView == .refresh {
            selector = #selector(KMChatConversationViewController.refreshButtonAction(_:))
            let refresh = UIImage(named: "refreshIcon", in: Bundle.km, compatibleWith: nil)
            let refreshIcon = refresh?.withRenderingMode(.alwaysTemplate).scale(with: CGSize(width: 20, height: 20))
            button = UIBarButtonItem(
                image: refreshIcon,
                style: .plain,
                target: self,
                action: selector
            )
            button.tintColor = configuration.refreshButtonIconColor
            
        } else {
            button = UIBarButtonItem(
                barButtonSystemItem: configuration.rightNavBarSystemIconForConversationView,
                target: self,
                action: selector
            )
        }
        return button
    }

    func setUpRightNavigationButtons() {
        let navigationItems = configuration.navigationItemsForConversationView
        var rightBarButtonItems: [UIBarButtonItem] = []
        if configuration.rateConversationMenuOption {
            if #available(iOS 14, *) {
                var menuItems: [UIAction] {
                   return [
                       UIAction(
                           title: localizedString(
                               forKey: "ConversationRatingMenuTitle",
                               withDefaultValue: SystemMessage.Feedback.ConversationRatingMenuTitle,
                               fileName: configuration.localizedStringFileName
                           ),
                           image: UIImage(named: "icon_favorite_active", in: Bundle.km, compatibleWith: nil),
                           handler: { (_) in
                               self.showFeedback()
                           }
                       )
                   ]
                }
                var ratingIcon = configuration.ratingMenuIcon
                if let icon = ratingIcon, icon != UIImage(named: "ic_menu", in: Bundle.km, compatibleWith: nil), icon.size.height > 25.0, icon.size.width > 25.0 {
                    ratingIcon = icon.withRenderingMode(.alwaysOriginal).scale(with: CGSize(width: 25, height: 25))
                }
                let morebutton = UIBarButtonItem(title: "", image: ratingIcon, primaryAction: nil, menu: UIMenu(title: "", image: nil, identifier: nil, options: [], children: menuItems))
                morebutton.accessibilityIdentifier = "more_button"
                rightBarButtonItems.append(morebutton)
            } else {
                let rateIcon = UIImage(named: "icon_favorite", in: Bundle.km, compatibleWith: nil)
                let rateBarButton = UIBarButtonItem(
                    image: rateIcon,
                    style: .plain,
                    target: self, action: #selector(showFeedback)
                )
                rateBarButton.accessibilityIdentifier = "rate"
                rightBarButtonItems.append(rateBarButton)
            }
        }
        
        if configuration.isRefreshButtonEnabled, let refreshButton = rightNavbarButton() {
            rightBarButtonItems.append(refreshButton)
        }
        for item in navigationItems {
            let uiBarButtonItem = item.barButton(target: self, action: #selector(customButtonEvent(_:)))

            if let barButtonItem = uiBarButtonItem {
                rightBarButtonItems.append(barButtonItem)
            }
        }
        if !rightBarButtonItems.isEmpty {
            navigationItem.rightBarButtonItems = rightBarButtonItems
        }
        configureNavigationBarButtonsForIOS26()
    }
    
    @objc open func showFeedback() {}
    
    @objc func customButtonEvent(_ sender: AnyObject) {
        guard let identifier = sender.tag else {
            return
        }
        NotificationCenter.default.post(name: NSNotification.Name(rawValue: KMChatNavigationItem.NSNotificationForConversationViewNavigationTap), object: self, userInfo: ["identifier": identifier])
    }

    @objc func refreshButtonAction(_: UIBarButtonItem) {
        viewModel.refresh()
    }

    @objc func sendRightNavBarButtonSelectionNotification(_: UIBarButtonItem) {
        let channelId = (viewModel.channelKey != nil) ? String(describing: viewModel.channelKey!) : ""
        let contactId = viewModel.contactId ?? ""
        let info: [String: Any] = ["ChannelId": channelId, "ContactId": contactId, "ConversationVC": self]

        NotificationCenter.default.post(name: NSNotification.Name(rawValue: "RightNavBarConversationViewAction"), object: info)
    }

    public func willSendMessage() {
        // Clear reply message and the view
        viewModel.clearSelectedMessageToReply()
        hideReplyMessageView()
        clearAutoSuggestionData()
    }

    public func updateTyingStatus(status: Bool, userId: String) {
        showNewTypingLabel(status: status)
    }

    public func clearAndReloadTable() {
        viewModel.clearViewModel()
        tableView.reloadData()
        audioPlayer.stopAudio()
        audioPlayer = KMChatAudioPlayer()
    }

    public func updateConversationProfile() {
        navigationItem.titleView = loadingIndicator
        loadingIndicator.startLoading(localizationFileName: configuration.localizedStringFileName)
        viewModel.currentConversationProfile { profile in
            guard let profile = profile else { return }
            self.loadingIndicator.stopLoading()
            self.navigationBar.updateView(profile: profile)
        }
        configureNavigationBarButtonsForIOS26()
    }
    
    public func showChatBarForOperator() {
        chatBar.isHidden = true
        bottomConstraint = chatBar.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        bottomConstraint?.isActive = true
        let indexPath = IndexPath(row: 0, section: viewModel.messageModels.count - 1)
        moveTableViewToBottom(indexPath: indexPath)
    }
    
    func showUploadRestrictionAlert() {
        let uploadrestrictionTitle = self.localizedString(
            forKey: "uploadRestrictionTitle",
            withDefaultValue: SystemMessage.Warning.uploadAttachmentRestrictionTitle,
            fileName: self.localizedStringFileName
        )
        
        let uploadrestrictionMessage = self.localizedString(
            forKey: "uploadRestrictionMessage",
            withDefaultValue: SystemMessage.Warning.uploadAttachmentRestrictionMessage,
            fileName: self.localizedStringFileName
        )
       
        self.showAlert(alertTitle: uploadrestrictionTitle, alertMessage: uploadrestrictionMessage)
    }
}

extension KMChatConversationViewController: KMChatCreateGroupChatAddFriendProtocol {
    func createGroupGetFriendInGroupList(friendsSelected _: [KMChatFriendViewModel], groupName: String, groupImgUrl: String?, friendsAdded: [KMChatFriendViewModel], groupDescription _: String?) {
        if viewModel.isGroup {
            viewModel.updateGroup(groupName: groupName, groupImage: groupImgUrl, friendsAdded: friendsAdded)
            _ = navigationController?.popToViewController(self, animated: true)
        }
    }
}

extension KMChatConversationViewController: KMChatShareLocationViewControllerDelegate {
    func locationDidSelected(geocode: Geocode, image _: UIImage) {
        let (message, indexPath) = viewModel.add(geocode: geocode, metadata: configuration.messageMetadata)
        guard let newMessage = message, let newIndexPath = indexPath else {
            return
        }
        tableView.beginUpdates()
        tableView.insertSections(IndexSet(integer: newIndexPath.section), with: .automatic)
        tableView.endUpdates()

        // Not scrolling down without the delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.tableView.scrollToBottom(animated: false)
        }
        viewModel.sendGeocode(message: newMessage, indexPath: newIndexPath)
    }
}

extension KMChatConversationViewController: KMChatLocationCellDelegate {
    func displayLocation(location: KMChatLocationPreviewViewModel) {
        let latLonString = String(format: "%f,%f", location.coordinate.latitude, location.coordinate.longitude)
        let locationString = String(format: "https://maps.google.com/maps?q=%@", latLonString)
        guard let locationUrl = URL(string: locationString) else { return }
        UIApplication.sharedUIApplication()?.open(locationUrl)
    }
}

extension KMChatConversationViewController: KMChatAudioPlayerProtocol, KMChatVoiceCellProtocol {
    func reloadVoiceCell() {
        for cell in tableView.visibleCells {
            guard let indexPath = tableView.indexPath(for: cell) else { return }
            if let message = viewModel.messageForRow(indexPath: indexPath) {
                if message.messageType == .voice, message.identifier == audioPlayer.getCurrentAudioTrack() {
                    print("voice cell reloaded with row: ", indexPath.row, indexPath.section)
                    tableView.reloadSections([indexPath.section], with: .none)
                    break
                }
            }
        }
    }

    // MAKR: Voice and Audio Delegate
    func playAudioPress(identifier: String) {
        DispatchQueue.main.async { [weak self] in
            NSLog("play audio pressed")
            guard let weakSelf = self else { return }

            // if we have previously play audio, stop it first
            if !weakSelf.audioPlayer.getCurrentAudioTrack().isEmpty, weakSelf.audioPlayer.getCurrentAudioTrack() != identifier {
                // pause
                NSLog("already playing, change it to pause")
                guard var lastMessage = weakSelf.viewModel.messageForRow(identifier: weakSelf.audioPlayer.getCurrentAudioTrack()) else { return }

                if Int(lastMessage.voiceCurrentDuration) > 0 {
                    lastMessage.voiceCurrentState = .pause
                    lastMessage.voiceCurrentDuration = weakSelf.audioPlayer.secLeft
                } else {
                    let lastMessageCopy = lastMessage
                    lastMessage.voiceCurrentDuration = lastMessageCopy.voiceTotalDuration
                    lastMessage.voiceCurrentState = .stop
                }
                weakSelf.audioPlayer.pauseAudio()
            }
            NSLog("now it will be played")
            // now play
            guard
                var currentVoice = weakSelf.viewModel.messageForRow(identifier: identifier),
                let section = weakSelf.viewModel.sectionFor(identifier: identifier)
            else { return }
            if currentVoice.voiceCurrentState == .playing {
                currentVoice.voiceCurrentState = .pause
                currentVoice.voiceCurrentDuration = weakSelf.audioPlayer.secLeft
                weakSelf.audioPlayer.pauseAudio()
                weakSelf.tableView.reloadSections([section], with: .none)
            } else {
                NSLog("reset time to total duration")
                // reset time to total duration
                if currentVoice.voiceCurrentState == .stop || currentVoice.voiceCurrentDuration < 1 {
                    let currentVoiceCopy = currentVoice
                    currentVoice.voiceCurrentDuration = currentVoiceCopy.voiceTotalDuration
                }

                if let data = currentVoice.voiceData {
                    let voice = data as NSData
                    // start playing
                    NSLog("Start playing")
                    weakSelf.audioPlayer.setAudioFile(data: voice, delegate: weakSelf, playFrom: currentVoice.voiceCurrentDuration, lastPlayTrack: currentVoice.identifier)
                    currentVoice.voiceCurrentState = .playing
                    weakSelf.tableView.reloadSections([section], with: .none)
                }
            }
        }
    }

    func audioPlaying(maxDuratation _: CGFloat, atSec: CGFloat, lastPlayTrack: String) {
        DispatchQueue.main.async { [weak self] in
            guard let weakSelf = self else { return }
            guard var currentVoice = weakSelf.viewModel.messageForRow(identifier: lastPlayTrack) else { return }
            if currentVoice.messageType == .voice {
                if currentVoice.identifier == lastPlayTrack {
                    if atSec <= 0 {
                        currentVoice.voiceCurrentState = .stop
                        currentVoice.voiceCurrentDuration = 0
                    } else {
                        currentVoice.voiceCurrentState = .playing
                        currentVoice.voiceCurrentDuration = atSec
                    }
                }
                print("audio playing id: ", currentVoice.identifier)
                weakSelf.reloadVoiceCell()
            }
        }
    }

    func audioStop(maxDuratation _: CGFloat, lastPlayTrack: String) {
        DispatchQueue.main.async { [weak self] in
            guard let weakSelf = self else { return }

            guard var currentVoice = weakSelf.viewModel.messageForRow(identifier: lastPlayTrack) else { return }
            if currentVoice.messageType == .voice {
                if currentVoice.identifier == lastPlayTrack {
                    currentVoice.voiceCurrentState = .stop
                    currentVoice.voiceCurrentDuration = 0.0
                }
            }
            guard let section = weakSelf.viewModel.sectionFor(identifier: lastPlayTrack) else { return }
            weakSelf.tableView.reloadSections([section], with: .none)
        }
    }

    func audioPause(maxDuration _: CGFloat, atSec: CGFloat, identifier: String) {
        DispatchQueue.main.async { [weak self] in
            guard let weakSelf = self else { return }

            // Validate section index
            guard let section = weakSelf.viewModel.sectionFor(identifier: identifier),
                  section < weakSelf.tableView.numberOfSections else {
                print("Invalid section for identifier: \(identifier)")
                return
            }

            // Validate message
            guard var currentVoice = weakSelf.viewModel.messageForRow(identifier: identifier),
                  currentVoice.messageType == .voice else {
                print("Invalid or non-voice message for identifier: \(identifier)")
                return
            }

            // Update message state
            currentVoice.voiceCurrentState = .pause
            currentVoice.voiceCurrentDuration = atSec

            // Perform batch updates safely
            weakSelf.tableView.performBatchUpdates({
                weakSelf.tableView.reloadSections(IndexSet(integer: section), with: .none)
            }, completion: nil)
        }
    }

    func stopAudioPlayer() {
        DispatchQueue.main.async { [weak self] in
            guard let weakSelf = self else { return }

            // Get the current track identifier
            let currentTrack = weakSelf.audioPlayer.getCurrentAudioTrack()
            
            // Validate message
            guard var lastMessage = weakSelf.viewModel.messageForRow(identifier: currentTrack),
                  lastMessage.voiceCurrentState == .playing,
                  let section = weakSelf.viewModel.sectionFor(identifier: currentTrack),
                  section < weakSelf.tableView.numberOfSections else {
                print("Invalid message or section for identifier: \(currentTrack)")
                return
            }

            // Pause the audio
            weakSelf.audioPlayer.pauseAudio()
            lastMessage.voiceCurrentState = .pause

            // Perform updates in batch
            weakSelf.tableView.performBatchUpdates({
                weakSelf.reloadVoiceCell()
            }, completion: nil)
        }
    }
}

extension KMChatConversationViewController: ALMQTTConversationDelegate {
    public func mqttDidConnected() {
        if individualLaunch {
            subscribeChannelToMqtt()
        }
    }
    
    public func userOnlineStatusChanged(_ contactId: String!, status: String!) {
        print("Status Changed \(String(describing: contactId)) \(String(describing: status))")
        updateAssigneeOnlineStatus(userId: contactId)
    }

    public func syncCall(_ alMessage: KMCoreMessage!, andMessageList _: NSMutableArray!) {
        guard let message = alMessage else { return }
        sync(message: message)
    }
    
    public func delivered(_ messageKey: String!, contactId: String!, withStatus status: Int32) {
        updateDeliveryReport(messageKey: messageKey, contactId: contactId, status: status)
    }

    public func updateStatus(forContact contactId: String!, withStatus status: Int32) {
        updateStatusReport(contactId: contactId, status: status)
    }

    public func updateTypingStatus(_: String!, userId: String!, status: Bool) {
        print("Typing status is", status)
        guard viewModel.contactId == userId || viewModel.channelKey != nil else {
            return
        }
        print("Contact id matched")
        showNewTypingLabel(status: status)
    }

    public func updateLastSeen(atStatus alUserDetail: KMCoreUserDetail!) {
        print("Last seen updated")
        guard let contact = contactService.loadContact(byKey: "userId", value: alUserDetail.userId) else {
            return
        }
        guard contact.userId == viewModel.contactId, !viewModel.isGroup else { return }
        navigationBar.updateStatus(isOnline: contact.connected, lastSeenAt: contact.lastSeenAt)
    }

    public func mqttConnectionClosed() {
        print("KMChatConversationVC mqtt connection closed.")
        if mqttRetryCount >= maxMqttRetryCount {
            return
        }
        guard shouldRetryConnectionToMQTT() else { return }
        var intervalSeconds = 0.0

        if mqttRetryCount == 1 {
            intervalSeconds = Double(Int.random(in: 1 ... 10) * 60)
        } else if mqttRetryCount == 2 {
            intervalSeconds = Double(Int.random(in: 11 ... 20) * 60)
        }
        mqttRetryCount += 1

        print("Retrying MQTT connection in KMChatConversationVC after seconds:", String(format: "%.f", intervalSeconds))

        DispatchQueue.main.asyncAfter(deadline: .now() + intervalSeconds) { [weak self] in
            guard let weakSelf = self,
                  weakSelf.shouldRetryConnectionToMQTT()
            else {
                return
            }
            weakSelf.alMqttConversationService.subscribeToConversation()
        }
    }

    public func reloadData(forUserBlockNotification _: String!, andBlockFlag _: Bool) {
        print("reload data")
        checkUserBlock()
    }

    public func updateUserDetail(_ userId: String!) {
        guard let userId = userId else { return }
        print("update user detail")
        viewModel.updateUserDetail(userId)
    }
    
    public func removeMessageFromConversation(message: KMCoreMessage) {
        viewModel.removeMessageFromTheConversation(message: message)
        tableView.reloadData()
    }

    private func shouldRetryConnectionToMQTT() -> Bool {
        guard ALDataNetworkConnection.checkDataNetworkAvailable(),
              UIApplication.sharedUIApplication()?.applicationState != .background else { return false }
        return true
    }
}

extension KMChatConversationViewController: KMChatCustomPickerDelegate {
    func filesSelected(images: [UIImage], gifs: [String], videos: [String], caption: String) {
        if images.count + gifs.count + videos.count == 1, caption.isEmpty {
            showPendingMedia(images: images, gifs: gifs, videos: videos)
            return
        }
        sendMediaFiles(images: images, gifs: gifs, videos: videos, caption: caption)
    }

    func sendMediaFiles(images: [UIImage], gifs: [String], videos: [String], caption: String) {
        let fileCount = images.count + videos.count + gifs.count
        for index in 0 ..< fileCount {
            if index < images.count {
                let image = images[index]
                guard image.getSizeInMb() < Double(KMCoreSettings.getMaxImageSizeForUploadInMB()) else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: {
                        self.showUploadRestrictionAlert()
                    })
                    continue
                }
                let (message, indexPath) = viewModel.send(
                    photo: image,
                    metadata: configuration.messageMetadata,
                    caption: caption
                )
                guard message != nil, let newIndexPath = indexPath else { return }
                //            DispatchQueue.main.async {
                tableView.beginUpdates()
                tableView.insertSections(IndexSet(integer: newIndexPath.section), with: .automatic)
                tableView.endUpdates()
                tableView.scrollToBottom(animated: false)
                //            }
                guard let cell = tableView.cellForRow(at: newIndexPath) as? KMChatMyPhotoPortalCell else { return }
                guard ALDataNetworkConnection.checkDataNetworkAvailable() else {
                    let notificationView = ALNotificationView()
                    notificationView.noDataConnectionNotificationView()
                    return
                }
                viewModel.uploadImage(view: cell, indexPath: newIndexPath)
            } else if index < gifs.count + images.count {
                let gif = gifs[index - images.count]
                if let size = FileManager().sizeOfFile(atPath: gif), size > KMCoreSettings.getMaxImageSizeForUploadInMB() * 1024 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: {
                        self.showUploadRestrictionAlert()
                    })
                    continue
                }

                guard let indexPath = viewModel.sendVideo(atPath: gif, sourceType: .photoLibrary, metadata: configuration.messageMetadata, caption: caption).1 else { continue }
                let newIndexPath = indexPath
                tableView.beginUpdates()
                tableView.insertSections(IndexSet(integer: newIndexPath.section), with: .automatic)
                tableView.endUpdates()
                tableView.scrollToBottom(animated: false)
                
                guard let cell = tableView.cellForRow(at: newIndexPath) as? KMChatMyPhotoPortalCell else { return }
                guard ALDataNetworkConnection.checkDataNetworkAvailable() else {
                    let notificationView = ALNotificationView()
                    notificationView.noDataConnectionNotificationView()
                    return
                }
                viewModel.uploadImage(view: cell, indexPath: newIndexPath)
            } else {
                let path = videos[index - images.count - gifs.count]
                
                if let size = FileManager().sizeOfFile(atPath: path), size > (KMCoreSettings.getMaxImageSizeForUploadInMB() * 1024) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: {
                        self.showUploadRestrictionAlert()
                    })
                    continue
                }
                guard let indexPath = viewModel.sendVideo(
                    atPath: path,
                    sourceType: .photoLibrary,
                    metadata: configuration.messageMetadata,
                    caption: caption
                ).1
                else { continue }
                tableView.beginUpdates()
                tableView.insertSections(IndexSet(integer: indexPath.section), with: .automatic)
                tableView.endUpdates()
                tableView.scrollToBottom(animated: false)
                guard let cell = tableView.cellForRow(at: indexPath) as? KMChatMyVideoCell else { return }
                guard ALDataNetworkConnection.checkDataNetworkAvailable() else {
                    let notificationView = ALNotificationView()
                    notificationView.noDataConnectionNotificationView()
                    return
                }
                viewModel.uploadVideo(view: cell, indexPath: indexPath)
            }
        }
    }
}

extension KMCoreChannel {
    static let ClosedStatus = 2

    var isClosedConversation: Bool {
        guard let conversationStatus = metadata[AL_CHANNEL_CONVERSATION_STATUS] as? String else {
            return false
        }
        return type == Int16(SUPPORT_GROUP.rawValue) &&
            Int(conversationStatus) ?? 0 == KMCoreChannel.ClosedStatus
    }
}
