import Foundation

/// The two asset classes WhatIfWallet supports (TRD Section 4.2).
enum AssetType: String, Codable, Sendable, CaseIterable, Identifiable {
    case stock, crypto

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .stock: "Stock"
        case .crypto: "Crypto"
        }
    }

    var pluralDisplayName: String {
        switch self {
        case .stock: "Stocks"
        case .crypto: "Crypto"
        }
    }
}
