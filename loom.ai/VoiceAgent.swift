import Foundation

enum QueryIntent: String, CaseIterable {
    case friendsOf = "friends_of"
    case whoLikes = "who_likes"
    case userInfo = "user_info"
    case connectionPath = "connection_path"
    case peopleNear = "people_near"
    case relationshipType = "relationship_type"
    case statisticsQuery = "statistics"
    case unknown = "unknown"
}

struct QueryResult {
    let intent: QueryIntent
    let rawQuery: String
    let response: String
    let confidence: Float
    let processingTime: TimeInterval
    let timestamp: Date
    let extractedEntities: [String]
}

class NaturalLanguageParser {
    private let intentPatterns: [QueryIntent: [String]] = [
        .friendsOf: ["friends of", "who are the friends", "list friends", "friends"],
        .whoLikes: ["who likes", "who enjoys", "interested in", "who is interested"],
        .userInfo: ["tell me about", "info on", "who is", "details on", "profile"],
        .connectionPath: ["path between", "how are", "connected to", "connection"],
        .peopleNear: ["near", "location", "in", "from"],
        .relationshipType: ["mentor", "colleague", "family", "acquaintance"],
        .statisticsQuery: ["statistics", "how many", "total", "count"]
    ]
    
    func parse(_ query: String) -> (intent: QueryIntent, confidence: Float, entities: [String]) {
        let lowerQuery = query.lowercased()
        var bestMatch: (intent: QueryIntent, confidence: Float) = (.unknown, 0.0)
        var entities: [String] = []
        
        for (intent, patterns) in intentPatterns {
            for pattern in patterns {
                if lowerQuery.contains(pattern) {
                    let confidence = min(1.0, Float(pattern.count) / Float(lowerQuery.count))
                    if confidence > bestMatch.confidence {
                        bestMatch = (intent, confidence)
                    }
                }
            }
        }

        entities = extractEntities(from: query)
        
        return (bestMatch.intent, bestMatch.confidence, entities)
    }
    
    private func extractEntities(from query: String) -> [String] {
        let commonPatterns = [
            ("friends of", ""),
            ("who likes", ""),
            ("who enjoys", ""),
            ("about", ""),
            ("interested in", ""),
            ("near", ""),
            ("in ", "")
        ]
        
        var entities: [String] = []
        let lowerQuery = query.lowercased()
        
        for (pattern, _) in commonPatterns {
            if let range = lowerQuery.range(of: pattern) {
                let remaining = String(lowerQuery[range.upperBound...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .split(separator: " ")
                    .prefix(2)
                    .joined(separator: " ")
                
                if !remaining.isEmpty {
                    entities.append(remaining)
                }
            }
        }
        
        return Array(Set(entities))
    }
}

class VoiceAgent {
    let graph: KnowledgeGraph
    private let parser: NaturalLanguageParser
    private(set) var queryHistory: [QueryResult] = []
    private let maxHistorySize = 100
    private let queue = DispatchQueue(label: "com.loom.voice-agent", attributes: .concurrent)
    
    init(graph: KnowledgeGraph) {
        self.graph = graph
        self.parser = NaturalLanguageParser()
    }
    
    func respondToQuery(_ query: String) -> String {
        let result = processQuery(query)
        return result.response
    }

    func processQuery(_ query: String) -> QueryResult {
        let startTime = Date()
        let (intent, confidence, entities) = parser.parse(query)
        
        let response: String
        switch intent {
        case .friendsOf:
            response = handleFriendsQuery(query: query, entities: entities)
        case .whoLikes:
            response = handleInterestQuery(query: query, entities: entities)
        case .userInfo:
            response = handleUserInfoQuery(query: query, entities: entities)
        case .connectionPath:
            response = handleConnectionPathQuery(query: query, entities: entities)
        case .peopleNear:
            response = handleLocationQuery(query: query, entities: entities)
        case .relationshipType:
            response = handleRelationshipQuery(query: query, entities: entities)
        case .statisticsQuery:
            response = handleStatisticsQuery(query: query)
        case .unknown:
            response = "I'm not sure what you're asking. Try asking about someone's friends, who likes something, or user connections."
        }
        
        let processingTime = Date().timeIntervalSince(startTime)
        
        let result = QueryResult(
            intent: intent,
            rawQuery: query,
            response: response,
            confidence: confidence,
            processingTime: processingTime,
            timestamp: Date(),
            extractedEntities: entities
        )
        
        addToHistory(result)
        return result
    }

    private func handleFriendsQuery(query: String, entities: [String]) -> String {
        guard !entities.isEmpty else {
            return "Please specify whose friends you want to know about."
        }
        
        let name = entities[0]
        let matchingUsers = graph.searchUsers(byName: name)
        
        guard let user = matchingUsers.first else {
            return "I couldn't find a user named '\(name)'."
        }
        
        let friends = graph.getFriends(of: user.id)
        
        if friends.isEmpty {
            return "\(user.name) has no friends in the network."
        } else {
            let friendNames = friends.map { $0.name }.joined(separator: ", ")
            let count = friends.count
            return "\(user.name) has \(count) friend\(count == 1 ? "" : "s"): \(friendNames)."
        }
    }
    
    private func handleInterestQuery(query: String, entities: [String]) -> String {
        guard !entities.isEmpty else {
            return "Please specify an interest you want to search for."
        }
        
        let interest = entities[0]
        let users = graph.findUsers(withInterest: interest)
        
        if users.isEmpty {
            return "No users found who are interested in '\(interest)'."
        } else {
            let names = users.map { $0.name }.joined(separator: ", ")
            let count = users.count
            return "\(count) user\(count == 1 ? "" : "s") interested in \(interest): \(names)."
        }
    }
    
    private func handleUserInfoQuery(query: String, entities: [String]) -> String {
        guard !entities.isEmpty else {
            return "Please specify which user you want information about."
        }
        
        let name = entities[0]
        let matchingUsers = graph.searchUsers(byName: name)
        
        guard let user = matchingUsers.first else {
            return "I couldn't find a user named '\(name)'."
        }
        
        var info = "\(user.name) "
        if let bio = user.bio {
            info += "(\(bio)) "
        }
        
        if !user.interests.isEmpty {
            info += "is interested in \(user.interests.joined(separator: ", ")). "
        }
        
        if let location = user.location {
            info += "Located in \(location). "
        }
        
        let friendCount = graph.getFriends(of: user.id).count
        info += "Has \(friendCount) friend\(friendCount == 1 ? "" : "s")."
        
        return info
    }
    
    private func handleConnectionPathQuery(query: String, entities: [String]) -> String {
        guard entities.count >= 2 else {
            return "Please specify two people to find the connection between. Example: 'How is Alice connected to Bob?'"
        }
        
        let firstName = entities[0]
        let secondName = entities[1]
        
        let firstMatches = graph.searchUsers(byName: firstName)
        let secondMatches = graph.searchUsers(byName: secondName)
        
        guard let firstUser = firstMatches.first, let secondUser = secondMatches.first else {
            return "I couldn't find one or both of the users specified."
        }
        
        if let path = graph.findConnectionPath(from: firstUser.id, to: secondUser.id) {
            if path.count == 1 {
                return "\(firstUser.name) and \(secondUser.name) are the same person."
            } else if path.count == 2 {
                return "\(firstUser.name) and \(secondUser.name) are directly connected."
            } else {
                let pathString = path.map { $0.name }.joined(separator: " → ")
                return "Connection path: \(pathString)"
            }
        } else {
            return "\(firstUser.name) and \(secondUser.name) don't have a connection in the network."
        }
    }
    
    private func handleLocationQuery(query: String, entities: [String]) -> String {
        guard !entities.isEmpty else {
            return "Please specify a location you want to search for."
        }
        
        let location = entities[0]
        let users = graph.searchUsers(byLocation: location)
        
        if users.isEmpty {
            return "No users found in '\(location)'."
        } else {
            let names = users.map { $0.name }.joined(separator: ", ")
            let count = users.count
            return "\(count) user\(count == 1 ? "" : "s") in \(location): \(names)."
        }
    }
    
    private func handleRelationshipQuery(query: String, entities: [String]) -> String {
        guard !entities.isEmpty else {
            return "Please specify whose relationships you want to explore."
        }
        
        let name = entities[0]
        let matchingUsers = graph.searchUsers(byName: name)
        
        guard let user = matchingUsers.first else {
            return "I couldn't find a user named '\(name)'."
        }
        
        let relationships = graph.getAllRelationships(of: user.id)
        
        if relationships.isEmpty {
            return "\(user.name) has no relationships in the network."
        } else {
            let groupedByType = Dictionary(grouping: relationships, by: { $0.relationship.type })
            var response = "\(user.name)'s relationships:\n"
            
            for (type, rels) in groupedByType {
                let names = rels.map { $0.user.name }.joined(separator: ", ")
                response += "  \(type.rawValue): \(names)\n"
            }
            
            return response.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    
    private func handleStatisticsQuery(query: String) -> String {
        let stats = graph.getGraphStatistics()
        
        var response = "📊 Network Statistics:\n"
        response += "  Total Users: \(stats.totalUsers)\n"
        response += "  Total Relationships: \(stats.totalRelationships)\n"
        response += "  Avg Relationships/User: \(String(format: "%.1f", stats.averageRelationshipsPerUser))\n"
        response += "  Unique Interests: \(stats.interestDistribution.count)\n"
        
        if !stats.locationDistribution.isEmpty && stats.locationDistribution.count <= 5 {
            let topLocations = stats.locationDistribution
                .sorted { $0.value > $1.value }
                .prefix(3)
                .map { "\($0.key) (\($0.value))" }
                .joined(separator: ", ")
            response += "  Top Locations: \(topLocations)\n"
        }
        
        return response.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func addToHistory(_ result: QueryResult) {
        queue.async(flags: .barrier) {
            self.queryHistory.append(result)
            
            if self.queryHistory.count > self.maxHistorySize {
                self.queryHistory.removeFirst(self.queryHistory.count - self.maxHistorySize)
            }
        }
    }
    
    func getQueryHistory() -> [QueryResult] {
        return queue.sync {
            queryHistory
        }
    }
    
    func clearHistory() {
        queue.async(flags: .barrier) {
            self.queryHistory.removeAll()
        }
    }

    func getSessionStatistics() -> (totalQueries: Int, averageConfidence: Float, averageProcessingTime: TimeInterval) {
        return queue.sync {
            let count = queryHistory.count
            let avgConfidence = count > 0 ? queryHistory.map { $0.confidence }.reduce(0, +) / Float(count) : 0
            let avgTime = count > 0 ? queryHistory.map { $0.processingTime }.reduce(0, +) / Double(count) : 0
            return (count, avgConfidence, avgTime)
        }
    }
}
