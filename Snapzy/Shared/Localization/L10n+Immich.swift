//
//  L10n+Immich.swift
//  Snapzy
//
//  Strings for the Immich share provider, its Settings section, and the offline queue.
//

import Foundation

extension L10n {
  nonisolated enum Immich {
    static func missingAPIKey(_ provider: String) -> String {
      format(
        "cloud.immich.missing-api-key",
        defaultValue: "No %@ API key. Create the key \"snapzy-share\" and store it in the login keychain (service snapzy-immich, account api-key), or enter it in Settings > Cloud.",
        comment: "Error when the Immich API key is missing; %@ is the provider name",
        provider
      )
    }
    static let queuedOffline = string(
      "cloud.immich.queued-offline",
      defaultValue: "Server unreachable. The share is queued and its link will be copied as soon as the server is back.",
      comment: "Shown when an Immich share is queued because the server is unreachable"
    )
    static let linkCopied = string(
      "cloud.immich.link-copied",
      defaultValue: "Link copied",
      comment: "Notification title after a queued Immich share finally uploads and its link is copied"
    )
    static func queuedShareSent(_ fileName: String) -> String {
      format(
        "cloud.immich.queued-share-sent",
        defaultValue: "%@ is online. Its link is on the clipboard.",
        comment: "Notification body after a queued share uploads; %@ is the file name",
        fileName
      )
    }
    static let serverSection = string(
      "cloud.immich.server-section",
      defaultValue: "Immich Server",
      comment: "Settings section title for the Immich server"
    )
    static let serverURL = string(
      "cloud.immich.server-url",
      defaultValue: "API URL",
      comment: "Label for the Immich API URL field"
    )
    static let serverURLTooltip = string(
      "cloud.immich.server-url-tooltip",
      defaultValue: "The API root of your Immich server, ending in /api.",
      comment: "Tooltip for the Immich API URL field"
    )
    static let publicURL = string(
      "cloud.immich.public-url",
      defaultValue: "Public link base",
      comment: "Label for the public share base URL field"
    )
    static let publicURLTooltip = string(
      "cloud.immich.public-url-tooltip",
      defaultValue: "Shared links are built as <base>/share/<key> (Immich Public Proxy).",
      comment: "Tooltip for the public share base URL field"
    )
    static let apiKey = string(
      "cloud.immich.api-key",
      defaultValue: "API Key",
      comment: "Label for the Immich API key field"
    )
    static let apiKeyTooltip = string(
      "cloud.immich.api-key-tooltip",
      defaultValue: "Leave empty to use the key stored in the login keychain (service snapzy-immich, account api-key).",
      comment: "Tooltip for the Immich API key field"
    )
    static let apiKeyFromKeychain = string(
      "cloud.immich.api-key-from-keychain",
      defaultValue: "From the login keychain",
      comment: "Placeholder of the Immich API key field"
    )
    static let apiKeyMissing = string(
      "cloud.immich.api-key-missing",
      defaultValue: "Missing",
      comment: "Shown when no Immich API key is stored"
    )
    static let addToAlbum = string(
      "cloud.immich.add-to-album",
      defaultValue: "Add each share to the album “Screenshots”",
      comment: "Toggle that adds Immich uploads to an album"
    )
    static let info = string(
      "cloud.immich.info",
      defaultValue: "Captures are uploaded archived, so they stay out of the photo timeline. Deleting a share removes only its link; the capture stays in Immich and in the album. Shares wait in a queue while the server is unreachable.",
      comment: "Note about how Immich uploads behave"
    )
    static let expirationInfo = string(
      "cloud.immich.expiration-info",
      defaultValue: "Links stop working after the selected period. Permanent links work until you delete them.",
      comment: "Note about Immich link expiry"
    )
    static let shareConfirmTitle = string(
      "cloud.immich.share-confirm-title",
      defaultValue: "Share these files?",
      comment: "Title of the confirmation before a share link from another app uploads files"
    )
    static func shareConfirmApp(_ appName: String) -> String {
      format(
        "cloud.immich.share-confirm-app",
        defaultValue: "%@ asks Snapzy to upload these files and copy a public link:",
        comment: "Confirmation body; %@ is the app that sent the link",
        appName
      )
    }
    static let shareConfirmUnknown = string(
      "cloud.immich.share-confirm-unknown",
      defaultValue: "Another app or a web page asks Snapzy to upload these files and copy a public link:",
      comment: "Confirmation body when the sender is unknown"
    )
    static let shareConfirmButton = string(
      "cloud.immich.share-confirm-button",
      defaultValue: "Share",
      comment: "Confirm button of the share confirmation"
    )
    static func shareConfirmMore(_ count: Int) -> String {
      format(
        "cloud.immich.share-confirm-more",
        defaultValue: "and %d more",
        comment: "Last line of the file list; %d is the number of files not listed",
        count
      )
    }
    static func queueTitle(_ count: Int) -> String {
      format(
        "cloud.immich.queue-title",
        defaultValue: "Waiting for the server (%d)",
        comment: "Uploads window header for queued Immich shares; %d is the count",
        count
      )
    }
    static func queueStalled(_ reason: String) -> String {
      format(
        "cloud.immich.queue-stalled",
        defaultValue: "Stopped: %@",
        comment: "Queued share that stopped retrying; %@ is the error",
        reason
      )
    }
    static let queueRetry = string(
      "cloud.immich.queue-retry",
      defaultValue: "Retry",
      comment: "Button that retries one queued share"
    )
    static let queueRetryAll = string(
      "cloud.immich.queue-retry-all",
      defaultValue: "Retry all",
      comment: "Button that retries every queued share"
    )
    static let queueRemove = string(
      "cloud.immich.queue-remove",
      defaultValue: "Remove from queue",
      comment: "Button that drops a queued share"
    )
    static let pendingDelete = string(
      "cloud.immich.pending-delete",
      defaultValue: "Deletion pending",
      comment: "Badge on an uploaded item whose cloud delete failed and is retried"
    )
    static func pendingDeleteRow(_ fileName: String) -> String {
      format(
        "cloud.immich.pending-delete-row",
        defaultValue: "Deletion pending: %@",
        comment: "Uploads window queue row for a delete that waits; %@ is the file name",
        fileName
      )
    }
    static func deleteKept(_ message: String) -> String {
      format(
        "cloud.immich.delete-kept",
        defaultValue: "The link may still be online, so the item stays and the delete is retried. %@",
        comment: "Error after a cloud delete failed; %@ is the lower-level error message",
        message
      )
    }
    static let nothingToShare = string(
      "cloud.immich.nothing-to-share",
      defaultValue: "Nothing to share: only images, GIFs, and videos can be shared.",
      comment: "Shown when a share request has no image or video"
    )
    static func linksCopied(_ count: Int) -> String {
      format(
        "cloud.immich.links-copied",
        defaultValue: "%d links copied",
        comment: "Toast after sharing several files; %d is the count",
        count
      )
    }
    static let clipboardEmpty = string(
      "cloud.immich.clipboard-empty",
      defaultValue: "The clipboard holds no image or video.",
      comment: "Shown when Share Clipboard finds nothing to share"
    )
    static let shareClipboard = string(
      "cloud.immich.share-clipboard",
      defaultValue: "Share Clipboard",
      comment: "Menu bar item that shares the clipboard image"
    )
    static let share = string(
      "cloud.immich.share",
      defaultValue: "Share",
      comment: "Button that shares a capture and copies its link"
    )
  }
}
