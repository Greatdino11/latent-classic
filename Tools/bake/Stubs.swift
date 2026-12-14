import Foundation

// Latent's FilmStock.swift looks up custom stocks through StockRegistry. The baker only needs the built-ins.
enum StockRegistry {
    static var customs: [FilmStock] { [] }
    static func stock(id: String) -> FilmStock? { nil }
}
