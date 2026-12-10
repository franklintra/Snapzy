//
//  ImmichAPIKeyStore.swift
//  Snapzy
//
//  Finds the Immich API key. Snapzy keeps its own Keychain item; when that is empty it
//  copies the dedicated key from the login keychain (service `snapzy-immich`, account
//  `api-key`), so Settings never has to show or ask for it.
//

import Foundation

enum ImmichAPIKeyStore {
  /// The key to use, or nil when neither item holds one.
  static func resolve(
    external: KeychainPasswordStoring = KeychainPasswordStore(service: ImmichDefaults.externalKeychainService)
  ) -> String? {
    if case .success(let stored) = CloudKeychainStore.read(item: .immichAPIKey, context: "immich.resolve"),
      !stored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    {
      return stored
    }
    return importExternal(external: external)
  }

  /// Copies the login-keychain key into Snapzy's item when it differs, for example after
  /// the key was rotated. Returns the new key, or nil when nothing changed.
  @discardableResult
  static func importExternal(
    external: KeychainPasswordStoring = KeychainPasswordStore(service: ImmichDefaults.externalKeychainService)
  ) -> String? {
    guard
      let value = external.read(account: ImmichDefaults.externalKeychainAccount)?
        .trimmingCharacters(in: .whitespacesAndNewlines),
      !value.isEmpty
    else {
      return nil
    }
    if case .success(let stored) = CloudKeychainStore.read(item: .immichAPIKey, context: "immich.import"),
      stored == value
    {
      return nil
    }
    do {
      try CloudKeychainStore.upsert(item: .immichAPIKey, value: value)
      DiagnosticLogger.shared.log(.info, .cloud, "Immich API key copied from the login keychain")
    } catch {
      DiagnosticLogger.shared.logError(.cloud, error, "Immich API key copy failed; using it for this session only")
    }
    return value
  }
}
