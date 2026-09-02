//
//  SavedView.swift
//  myDeviceRecords
//
//  A named inventory query stored on the server, per user. The server keeps
//  the query as opaque JSON; this is the only place that knows it is a
//  `DeviceQuery`.
//

import Foundation

nonisolated struct SavedView: Identifiable, Decodable, Equatable, Sendable {
    let id: UUID
    var name: String
    var query: DeviceQuery
    var position: Int
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, name, query, position
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        position = try container.decodeIfPresent(Int.self, forKey: .position) ?? 0
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        // A view saved by a newer build may carry a facet this one doesn't
        // know. Falling back to an empty query keeps the name in the list
        // rather than dropping the whole response.
        query = (try? container.decode(DeviceQuery.self, forKey: .query)) ?? DeviceQuery()
    }

    init(id: UUID = UUID(), name: String, query: DeviceQuery, position: Int = 0) {
        self.id = id
        self.name = name
        self.query = query
        self.position = position
        self.createdAt = Date()
        self.updatedAt = Date()
    }
}

nonisolated extension DeviceQuery {
    /// The query as a JSON object, for the saved-views endpoints.
    var jsonObject: [String: Any] {
        guard let data = try? JSONEncoder().encode(self),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }
}
