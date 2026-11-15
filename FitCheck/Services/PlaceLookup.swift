import CoreLocation
import MapKit

/// A place the wearer named, as the search sheet lists it.
///
/// Only the label and the coordinate: the lookup is a way to turn a name into a
/// point on the map, and everything else about a place — the forecast for it —
/// is `WeatherService`'s business.
struct PlaceSuggestion: Identifiable, Sendable {
    let name: String
    let coordinate: CLLocationCoordinate2D

    /// The label is what the row shows, and MapKit does not hand the same label
    /// back for two different places.
    var id: String { name }
}

/// The one thing `PlaceLookup` asks of the map: turn a trimmed query into rows
/// the sheet can show.
///
/// It is a protocol so the lookup's own rules — what a query must be before it
/// is worth spending — can be exercised without MapKit, which cannot answer off
/// the device's map stack and never at all in the unit target.
@MainActor
protocol PlaceSearching {
    /// What the maps stack made of this query, in the order it returned them.
    /// Failure is silence — an empty list — rather than a thrown error.
    func places(matching query: String) async -> [PlaceSuggestion]
}

/// The real search: MapKit answers it, so nothing here talks to a server of
/// ours. A query leaves the device through Apple's map stack exactly as a
/// search in Maps would.
struct MapKitPlaceSearch: PlaceSearching {

    func places(matching query: String) async -> [PlaceSuggestion] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        // Towns and regions, not shops: the wearer is naming a place to read a
        // forecast for, and a point of interest would be a worse answer.
        request.resultTypes = .address

        do {
            let response = try await MKLocalSearch(request: request).start()
            return response.mapItems.compactMap(suggestion(for:))
        } catch {
            return []
        }
    }

    /// "Pisa, Italy" — the town and the wider area, which is the pair that tells
    /// two places of the same name apart. A result that names no town at all
    /// falls back to whatever MapKit called it.
    private func suggestion(for item: MKMapItem) -> PlaceSuggestion? {
        let representations = item.addressRepresentations
        guard let town = [representations?.cityName, item.name]
            .compactMap(\.self)
            .first(where: { !$0.isEmpty })
        else { return nil }

        let name = representations?.regionName.map { "\(town), \($0)" } ?? town
        return PlaceSuggestion(name: name, coordinate: item.location.coordinate)
    }
}

/// Turns "somewhere the wearer can name" into a coordinate, for the days when
/// the device will not say where it is.
///
/// The threshold lives here rather than in the search sheet so every caller
/// inherits it, and it is applied before the searcher is touched: a query too
/// short to mean anything costs no request at all.
@MainActor
final class PlaceLookup {

    /// Below this a query means nothing: one letter matches half the map, so it
    /// would spend a request on a list nobody can use.
    static let minimumQueryLength = 2

    private let searcher: any PlaceSearching

    /// The default is the MapKit search, so the sheet keeps asking the same
    /// question; a test hands in its own searcher instead.
    init(searcher: any PlaceSearching = MapKitPlaceSearch()) {
        self.searcher = searcher
    }

    func search(_ query: String) async -> [PlaceSuggestion] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= Self.minimumQueryLength else { return [] }

        return await searcher.places(matching: trimmed)
    }
}
