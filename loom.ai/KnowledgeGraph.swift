import Foundation

enum RelationshipType: String, Codable {
    case friend = "friend"
    case colleague = "colleague"
    case mentor = "mentor"
    case mentee = "mentee"
    case family = "family"
    case acquaintance = "acquaintance"
}

struct UserRelationship: Codable, Hashable {
    let targetUserId: Int
    let type: RelationshipType
    let connectedAt: Date
    let strength: Float
    
    enum CodingKeys: String, CodingKey {
        case targetUserId = "target_user_id"
        case type
        case connectedAt = "connected_at"
        case strength
    }
}

struct UserNode: Codable, Hashable {
    let id: Int
    let name: String
    let email: String
    let bio: String?
    let interests: [String]
    let relationships: [UserRelationship]
    let location: String?
    let joinDate: Date?
    let profileImageURL: String?
    let isActive: Bool
    
    var friends: [Int] {
        relationships.filter { $0.type == .friend }.map { $0.targetUserId }
    }
    
    enum CodingKeys: String, CodingKey {
        case id
        case name
        case email
        case bio
        case interests
        case relationships
        case location
        case joinDate = "join_date"
        case profileImageURL = "profile_image_url"
        case isActive = "is_active"
    }
}

struct SearchResult {
    let users: [UserNode]
    let searchTerm: String
    let executionTime: TimeInterval
    let resultCount: Int
}

struct GraphStatistics {
    let totalUsers: Int
    let totalRelationships: Int
    let averageRelationshipsPerUser: Float
    let interestDistribution: [String: Int]
    let locationDistribution: [String: Int]
}

class KnowledgeGraph {
    private(set) var users: [Int: UserNode] = [:]
    private(set) var searchCache: [String: SearchResult] = [:]
    private(set) var pathCache: [String: [UserNode]] = [:]

    private let cacheExpiration: TimeInterval = 300
    private var cacheTimestamps: [String: Date] = [:]
    private let queue = DispatchQueue(label: "com.loom.knowledge-graph", attributes: .concurrent)

    func addUser(_ user: UserNode) {
        queue.async(flags: .barrier) {
            self.users[user.id] = user
            self.invalidateCache()
        }
    }
    
    func addUsers(_ newUsers: [UserNode]) {
        queue.async(flags: .barrier) {
            newUsers.forEach { self.users[$0.id] = $0 }
            self.invalidateCache()
        }
    }
    
    func getUser(by id: Int) -> UserNode? {
        return queue.sync {
            users[id]
        }
    }
    
    func getUserCount() -> Int {
        return queue.sync {
            users.count
        }
    }
   
    func getFriends(of userId: Int) -> [UserNode] {
        guard let user = queue.sync(execute: { users[userId] }) else { return [] }
        return queue.sync {
            user.relationships
                .filter { $0.type == .friend }
                .compactMap { users[$0.targetUserId] }
        }
    }
    
    func getRelationships(of userId: Int, ofType type: RelationshipType) -> [UserNode] {
        guard let user = queue.sync(execute: { users[userId] }) else { return [] }
        return queue.sync {
            user.relationships
                .filter { $0.type == type }
                .compactMap { users[$0.targetUserId] }
        }
    }
    
    func getAllRelationships(of userId: Int) -> [(user: UserNode, relationship: UserRelationship)] {
        guard let user = queue.sync(execute: { users[userId] }) else { return [] }
        return queue.sync {
            user.relationships.compactMap { rel in
                if let targetUser = users[rel.targetUserId] {
                    return (targetUser, rel)
                }
                return nil
            }
        }
    }

    func findUsers(withInterest interest: String) -> [UserNode] {
        let cacheKey = "interest_\(interest.lowercased())"
        

        if let cached = queue.sync(execute: { searchCache[cacheKey] }),
           let timestamp = queue.sync(execute: { cacheTimestamps[cacheKey] }),
           Date().timeIntervalSince(timestamp) < cacheExpiration {
            return cached.users
        }
        
        let startTime = Date()
        let results = queue.sync {
            users.values.filter { user in
                user.interests.contains { $0.lowercased() == interest.lowercased() }
            }
        }
        
        let executionTime = Date().timeIntervalSince(startTime)
        let searchResult = SearchResult(
            users: results,
            searchTerm: interest,
            executionTime: executionTime,
            resultCount: results.count
        )
        
        queue.async(flags: .barrier) {
            self.searchCache[cacheKey] = searchResult
            self.cacheTimestamps[cacheKey] = Date()
        }
        
        return results
    }
    
    func searchUsers(byName name: String) -> [UserNode] {
        let cacheKey = "name_\(name.lowercased())"
        
        if let cached = queue.sync(execute: { searchCache[cacheKey] }),
           let timestamp = queue.sync(execute: { cacheTimestamps[cacheKey] }),
           Date().timeIntervalSince(timestamp) < cacheExpiration {
            return cached.users
        }
        
        let results = queue.sync {
            users.values.filter { user in
                user.name.lowercased().contains(name.lowercased())
            }
        }
        
        let searchResult = SearchResult(
            users: results,
            searchTerm: name,
            executionTime: 0,
            resultCount: results.count
        )
        
        queue.async(flags: .barrier) {
            self.searchCache[cacheKey] = searchResult
            self.cacheTimestamps[cacheKey] = Date()
        }
        
        return results
    }
    
    func searchUsers(byLocation location: String) -> [UserNode] {
        return queue.sync {
            users.values.filter { user in
                guard let userLocation = user.location else { return false }
                return userLocation.lowercased().contains(location.lowercased())
            }
        }
    }

    func findConnectionPath(from sourceId: Int, to targetId: Int) -> [UserNode]? {
        let cacheKey = "path_\(sourceId)_\(targetId)"
        
        if let cached = queue.sync(execute: { pathCache[cacheKey] }) {
            return cached
        }
        
        guard queue.sync(execute: { users[sourceId] != nil && users[targetId] != nil }) else {
            return nil
        }
        
        let path = breadthFirstSearch(from: sourceId, to: targetId)
        
        queue.async(flags: .barrier) {
            if let path = path {
                self.pathCache[cacheKey] = path
            }
        }
        
        return path
    }
    
    private func breadthFirstSearch(from sourceId: Int, to targetId: Int) -> [UserNode]? {
        var visited: Set<Int> = []
        var queue: [(id: Int, path: [UserNode])] = []
        
        if let sourceUser = self.users[sourceId] {
            queue.append((sourceId, [sourceUser]))
        }
        
        while !queue.isEmpty {
            let (currentId, currentPath) = queue.removeFirst()
            
            if currentId == targetId {
                return currentPath
            }
            
            guard !visited.contains(currentId) else { continue }
            visited.insert(currentId)
            
            guard let currentUser = self.users[currentId] else { continue }
            
            for relationship in currentUser.relationships {
                let nextId = relationship.targetUserId
                if !visited.contains(nextId), let nextUser = self.users[nextId] {
                    var nextPath = currentPath
                    nextPath.append(nextUser)
                    queue.append((nextId, nextPath))
                }
            }
        }
        
        return nil
    }

    func getGraphStatistics() -> GraphStatistics {
        return queue.sync {
            var interestCount: [String: Int] = [:]
            var locationCount: [String: Int] = [:]
            var totalRelationships = 0
            
            users.values.forEach { user in
                user.interests.forEach { interest in
                    interestCount[interest, default: 0] += 1
                }
                
                if let location = user.location {
                    locationCount[location, default: 0] += 1
                }
                
                totalRelationships += user.relationships.count
            }
            
            let avgRelationships = users.isEmpty ? 0 : Float(totalRelationships) / Float(users.count)
            
            return GraphStatistics(
                totalUsers: users.count,
                totalRelationships: totalRelationships,
                averageRelationshipsPerUser: avgRelationships,
                interestDistribution: interestCount,
                locationDistribution: locationCount
            )
        }
    }

    private func invalidateCache() {
        searchCache.removeAll()
        pathCache.removeAll()
        cacheTimestamps.removeAll()
    }
    
    func clearCache() {
        queue.async(flags: .barrier) {
            self.invalidateCache()
        }
    }
}
