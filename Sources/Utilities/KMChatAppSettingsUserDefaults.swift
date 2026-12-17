//
//  KMChatAppSettingsUserDefaults.swift
//  KommunicateChatUI-iOS-SDK
//
//  Created by Sunil on 29/04/20.
//

import Foundation
import KommunicateCore_iOS_SDK
import UIKit

/// `KMChatAppSettingsUserDefaults` is used for handling the app settings and storing the data
public struct KMChatAppSettingsUserDefaults {
    // MARK: - Internal properties

    let navigationBarProxy = UINavigationBar.appearance(whenContainedInInstancesOf: [KMChatBaseNavigationViewController.self])

    let appSettingsKey = "KMChat_APP_SETTINGS"

    // MARK: - Public Initialization

    public init() {}

    // MARK: - Public methods

    /// Primary color of the app
    public func getAppPrimaryColor() -> UIColor {
        if let appSettings = getAppSettings() {
            return UIColor(hexString: appSettings.primaryColor)
        }
        return UIColor.navigationOceanBlue()
    }
    
    /// This method is used for set the CSAT Rating Base
    public func setCSATRatingBase(value: Int) {
        let appSettings = getDefaultAppSettings()
        appSettings.csatRatingBase = value
        setAppSettings(appSettings: appSettings)
    }
    
    /// CSAT Rating Base
    public func getCSATRatingBase() -> Int {
        if let appSettings = getAppSettings() {
            return appSettings.csatRatingBase
        }
        return 3
    }
    
    /// This method is used for set the primary color of app
    public func setAppPrimaryColorColor(color: UIColor) {
        var appSettings = getAppSettings()

        if appSettings == nil {
            appSettings = KMChatAppSettings(primaryColor: color.toHexString())
        }

        guard let settings = appSettings else {
            return
        }

        settings.primaryColor = color.toHexString()
        setAppSettings(appSettings: settings)
    }

    /// App navigation bar tint color
    public func getAppBarTintColor() -> UIColor {
        if let barTintColor = navigationBarProxy.barTintColor {
            return barTintColor
        }
        return getAppPrimaryColor()
    }

    /// This method is used for set the sent message background color
    public func setSentMessageBackgroundColor(color: UIColor) {
        let appSettings = getDefaultAppSettings()
        appSettings.sentMessageBackgroundColor = color.toHexString()
        setAppSettings(appSettings: appSettings)
    }

    /// Sent message background color
    public func getSentMessageBackgroundColor() -> UIColor {
        if let appSettings = getAppSettings(), let sentMessageBackgroundColor = appSettings.sentMessageBackgroundColor {
            return UIColor(hexString: sentMessageBackgroundColor)
        }
        return KMChatMessageStyle.sentBubble.color
    }

    /// Attachment icons tint color
    func getAccentColor() -> UIColor {
        if let attachmentIconsTintColor = getAppSettings()?.attachmentIconsTintColor {
            return UIColor(hexString: attachmentIconsTintColor)
        }
        return getAppPrimaryColor()
    }

    public func getAttachmentIconsTintColor() -> UIColor {
        if let existingAppSettings = getAppSettings(), let attachmentIconsTintColor = existingAppSettings.attachmentIconsTintColor {
            return UIColor(hexString: attachmentIconsTintColor)
        }
        return UIColor.gray
    }

    /// This method is used for to set a attachmentIcons tint color
    public func setAttachmentIconsTintColor(color: UIColor) {
        let appSettings = getDefaultAppSettings()
        appSettings.attachmentIconsTintColor = color.toHexString()
        setAppSettings(appSettings: appSettings)
    }

    /// This method is used for to set received message background color
    public func setReceivedMessageBackgroundColor(color: UIColor) {
        let appSettings = getDefaultAppSettings()
        appSettings.receivedMessageBackgroundColor = color.toHexString()
        setAppSettings(appSettings: appSettings)
    }

    /// Received message background color
    public func getReceivedMessageBackgroundColor() -> UIColor {
        if let appSettings = getAppSettings(), let receivedMessageBackgroundColor = appSettings.receivedMessageBackgroundColor {
            return UIColor(hexString: receivedMessageBackgroundColor)
        }
        return KMChatMessageStyle.receivedBubble.color
    }

    /// This method is used to set the button primary color in rich messages
    public func setButtonPrimaryColor(color: UIColor) {
        let appSettings = getDefaultAppSettings()
        appSettings.buttonPrimaryColor = color.toHexString()
        setAppSettings(appSettings: appSettings)
    }

    /// Button primary color
    public func getButtonPrimaryColor() -> UIColor {
        if let appSettings = getAppSettings(),
           let buttonPrimaryColor = appSettings.buttonPrimaryColor {
            return UIColor(hexString: buttonPrimaryColor)
        }
        return UIColor.actionButtonColor()
    }

    /// If you want to override all the app settings then you can use this method.
    public func setAppSettings(appSettings: KMChatAppSettings) {
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: appSettings, requiringSecureCoding: false) else {
            print("Failed to set the app settings in UserDefaults")
            return
        }
        UserDefaults.standard.set(data, forKey: appSettingsKey)
    }

    /// This method will be used to set app settings from outside for set primary color, sent message, received message etc.
    public func updateOrSetAppSettings(appSettings: KMChatAppSettings) {
        let existingAppSettings = getAppSettings()

        if existingAppSettings == nil {
            setAppSettings(appSettings: appSettings)
        } else {
            /// Keep the sent message or received message background color . If some one set from MessageStyle
            if let settings = existingAppSettings,
               let existingSentMessageBackgroundColor = settings.sentMessageBackgroundColor {
                appSettings.sentMessageBackgroundColor = existingSentMessageBackgroundColor
            }

            if let settings = existingAppSettings,
               let existingReceivedMessageBackgroundColor = settings.receivedMessageBackgroundColor {
                appSettings.receivedMessageBackgroundColor = existingReceivedMessageBackgroundColor
            }

            if let settings = existingAppSettings,
               let existingButtonPrimaryColor = settings.buttonPrimaryColor {
                appSettings.buttonPrimaryColor = existingButtonPrimaryColor
            }
            setAppSettings(appSettings: appSettings)
        }
        UserDefaults.standard.set(appSettings.hidePostCTAEnabled, forKey: "HidePostCTAEnabled")

        KMCoreSettings.setDefaultOverrideuploadUrl(appSettings.defaultUploadOverrideUrl ?? "")
        KMCoreSettings.setDefaultOverrideuploadHeaders(NSMutableDictionary(dictionary: appSettings.defaultUploadOverrideHeaders ?? [:]))
    }

    /// This method will be used for getting the app settings data
    public func getAppSettings() -> KMChatAppSettings? {
        guard let data = UserDefaults.standard.object(forKey: appSettingsKey) as? Data,
              let appSettings = try? NSKeyedUnarchiver.unarchivedObject(ofClass: KMChatAppSettings.self, from: data)
        else {
            return nil
        }
        return appSettings
    }

    /// This method is used for clearing the user defaults data.
    public func clear() {
        let dictionary = UserDefaults.standard.dictionaryRepresentation()
        let keyArray = dictionary.keys
        for key in keyArray {
            if key.hasPrefix("KMChat") {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    // MARK: - Private methods

    /// This method is for app settings with default primary color values init if the appSettings is nil.
    private func getDefaultAppSettings() -> KMChatAppSettings {
        guard let appSettings = getAppSettings() else {
            return KMChatAppSettings(primaryColor: UIColor.navigationOceanBlue().toHexString())
        }
        return appSettings
    }
}

/// `KMChatAppSettings`class is used for creating a app settings details
public class KMChatAppSettings: NSObject, NSSecureCoding {
    public static var supportsSecureCoding: Bool = true

    enum CoderKey {
        static let primaryColor = "primaryColor"
        static let showPoweredBy = "showPoweredBy"
        static let secondaryColor = "secondaryColor"
        static let sentMessageBackgroundColor = "sentMessageBackgroundColor"
        static let receivedMessageBackgroundColor = "receivedMessageBackgroundColor"
        static let attachmentIconsTintColor = "attachmentIconsTintColor"
        static let buttonPrimaryColor = "buttonPrimaryColor"
        static let hidePostCTAEnabled = "hidePostCTAEnabled"
        static let defaultUploadOverrideUrl = "defaultUploadOverrideUrl"
        static let defaultUploadOverrideHeaders = "defaultUploadOverrideHeaders"
        static let sasT = "sasT"
        static let csatRatingBase = "csatRatingBase"
        static let botTypingIndicatorInterval = "botTypingIndicatorInterval"
        static let speechToTextEnabled = "speechToTextEnabled"
    }

    var primaryColor: String

    // MARK: - Public properties

    public var showPoweredBy: Bool = false
    public var secondaryColor: String?
    public var sentMessageBackgroundColor: String?
    public var receivedMessageBackgroundColor: String?
    public var attachmentIconsTintColor: String?
    public var buttonPrimaryColor: String?
    public var hidePostCTAEnabled: Bool = false
    public var defaultUploadOverrideUrl: String?
    public var defaultUploadOverrideHeaders: [String: String]?
    public var sasT: String?
    public var csatRatingBase: Int = 3
    public var botTypingIndicatorInterval: Int = 0
    public var speechToTextEnabled: Bool = false

    // MARK: - Public Initialization

    public init(primaryColor: String) {
        self.primaryColor = primaryColor
    }

    public required init?(coder: NSCoder) {
        guard let primaryColor = coder.decodeObject(of: NSString.self, forKey: CoderKey.primaryColor) as String? else {
            return nil
        }
        self.primaryColor = primaryColor

        showPoweredBy = coder.decodeBool(forKey: CoderKey.showPoweredBy)
        secondaryColor = coder.decodeObject(of: NSString.self, forKey: CoderKey.secondaryColor) as String?
        sentMessageBackgroundColor = coder.decodeObject(of: NSString.self, forKey: CoderKey.sentMessageBackgroundColor) as String?
        receivedMessageBackgroundColor = coder.decodeObject(of: NSString.self, forKey: CoderKey.receivedMessageBackgroundColor) as String?
        attachmentIconsTintColor = coder.decodeObject(of: NSString.self, forKey: CoderKey.attachmentIconsTintColor) as String?
        buttonPrimaryColor = coder.decodeObject(of: NSString.self, forKey: CoderKey.buttonPrimaryColor) as String?
        hidePostCTAEnabled = coder.decodeBool(forKey: CoderKey.hidePostCTAEnabled)
        defaultUploadOverrideUrl = coder.decodeObject(of: NSString.self, forKey: CoderKey.defaultUploadOverrideUrl) as String?

        defaultUploadOverrideHeaders = coder.decodeObject(
            of: [NSDictionary.self, NSString.self],
            forKey: CoderKey.defaultUploadOverrideHeaders
        ) as? [String: String]
        sasT = coder.decodeObject(of: NSString.self, forKey: CoderKey.sasT) as String?

        csatRatingBase = coder.decodeInteger(forKey: CoderKey.csatRatingBase)
        botTypingIndicatorInterval = coder.decodeInteger(forKey: CoderKey.botTypingIndicatorInterval)
        speechToTextEnabled = coder.decodeBool(forKey: CoderKey.speechToTextEnabled)
    }

    // MARK: - Public methods

    public func encode(with coder: NSCoder) {
        coder.encode(primaryColor, forKey: CoderKey.primaryColor)
        coder.encode(showPoweredBy, forKey: CoderKey.showPoweredBy)
        coder.encode(secondaryColor, forKey: CoderKey.secondaryColor)
        coder.encode(sentMessageBackgroundColor, forKey: CoderKey.sentMessageBackgroundColor)
        coder.encode(receivedMessageBackgroundColor, forKey: CoderKey.receivedMessageBackgroundColor)
        coder.encode(attachmentIconsTintColor, forKey: CoderKey.attachmentIconsTintColor)
        coder.encode(buttonPrimaryColor, forKey: CoderKey.buttonPrimaryColor)
        coder.encode(hidePostCTAEnabled, forKey: CoderKey.hidePostCTAEnabled)
        coder.encode(defaultUploadOverrideUrl, forKey: CoderKey.defaultUploadOverrideUrl)
        coder.encode(defaultUploadOverrideHeaders, forKey: CoderKey.defaultUploadOverrideHeaders)
        coder.encode(sasT, forKey: CoderKey.sasT)
        coder.encode(csatRatingBase, forKey: CoderKey.csatRatingBase)
        coder.encode(botTypingIndicatorInterval, forKey: CoderKey.botTypingIndicatorInterval)
        coder.encode(speechToTextEnabled, forKey: CoderKey.speechToTextEnabled)
    }
}
