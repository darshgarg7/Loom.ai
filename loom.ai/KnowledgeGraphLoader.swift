import Foundation

enum GraphLoaderError: LocalizedError {
    case fileNotFound(String)
    case decodingFailed(String)
    case invalidFormat(String)
    case dataCorrupted(String)
    
    var errorDescription: String? {
        switch self {
        case .fileNotFound(let fileName):
            return "Could not find \(fileName).json in bundle"
        case .decodingFailed(let details):
            return "Failed to decode JSON: \(details)"
        case .invalidFormat(let details):
            return "Invalid data format: \(details)"
        case .dataCorrupted(let details):
            return "Data appears to be corrupted: \(details)"
        }
    }
}

struct LoadingStatistics {
    let usersLoaded: Int
    let totalRelationships: Int
    let uniqueInterests: Int
    let loadingTime: TimeInterval
    let timestamp: Date
    let sourceFileName: String
}

class KnowledgeGraphLoader {
    static private let queue = DispatchQueue(label: "com.loom.graph-loader", attributes: .concurrent)
    static private var cachedGraphs: [String: KnowledgeGraph] = [:]
    static private var loadingStatistics: [String: LoadingStatistics] = [:]

    // Loads users synchronously from a JSON file in the bundle
    // Returns an array of loaded UserNode objects
    static func loadUsers(from fileName: String) throws -> [UserNode] {
        guard let url = Bundle.main.url(forResource: fileName, withExtension: "json") else {
            throw GraphLoaderError.fileNotFound(fileName)
        }
        
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let users = try decoder.decode([UserNode].self, from: data)
            
            guard !users.isEmpty else {
                throw GraphLoaderError.invalidFormat("JSON file contains no users")
            }
            
            return users
        } catch let decodingError as DecodingError {
            throw GraphLoaderError.decodingFailed(decodingError.localizedDescription)
        } catch {
            throw GraphLoaderError.dataCorrupted(error.localizedDescription)
        }
    }
    
    // Loads users asynchronously with completion handler
    // Closure called with result (users or error)
    static func loadUsersAsync(from fileName: String, completion: @escaping (Result<[UserNode], GraphLoaderError>) -> Void) {
        queue.async {
            do {
                let users = try loadUsers(from: fileName)
                completion(.success(users))
            } catch let error as GraphLoaderError {
                completion(.failure(error))
            } catch {
                completion(.failure(.dataCorrupted("Unknown error during loading")))
            }
        }
    }

    // Creates and populates a knowledge graph from a JSON file
    // Returns a fully populated KnowledgeGraph
    static func populateGraph(from fileName: String) -> KnowledgeGraph {
        do {
            let users = try loadUsers(from: fileName)
            return createGraph(from: users, fileName: fileName)
        } catch {
            print("Error loading graph: \(error.localizedDescription)")
            return KnowledgeGraph()
        }
    }
    
    // Creates and populates a knowledge graph asynchronously
    // Closure called with the populated graph
    static func populateGraphAsync(from fileName: String, completion: @escaping (KnowledgeGraph) -> Void) {
        queue.async {
            do {
                let users = try loadUsers(from: fileName)
                let graph = createGraph(from: users, fileName: fileName)
                DispatchQueue.main.async {
                    completion(graph)
                }
            } catch {
                print("Error loading graph: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    completion(KnowledgeGraph())
                }
            }
        }
    }

    // Gets or creates a cached knowledge graph
    // Returns a cached or newly created KnowledgeGraph
    static func getCachedGraph(from fileName: String) -> KnowledgeGraph {
        return queue.sync {
            if let cachedGraph = cachedGraphs[fileName] {
                return cachedGraph
            }
            
            let graph = populateGraph(from: fileName)
            queue.async(flags: .barrier) {
                cachedGraphs[fileName] = graph
            }
            return graph
        }
    }

    static func clearCache(for fileName: String) {
        queue.async(flags: .barrier) {
            cachedGraphs.removeValue(forKey: fileName)
            loadingStatistics.removeValue(forKey: fileName)
        }
    }

    static func clearAllCaches() {
        queue.async(flags: .barrier) {
            cachedGraphs.removeAll()
            loadingStatistics.removeAll()
        }
    }

    // Gets loading statistics for a specific file
    // - Returns LoadingStatistics if available, nil otherwise
    static func getLoadingStatistics(for fileName: String) -> LoadingStatistics? {
        return queue.sync {
            loadingStatistics[fileName]
        }
    }

    static func getAllStatistics() -> [String: LoadingStatistics] {
        return queue.sync {
            loadingStatistics
        }
    }
    
    private static func createGraph(from users: [UserNode], fileName: String) -> KnowledgeGraph {
        let startTime = Date()
        let graph = KnowledgeGraph()
        
        graph.addUsers(users)
        
        let loadingTime = Date().timeIntervalSince(startTime)
        
        var totalRelationships = 0
        var uniqueInterests: Set<String> = []
        
        users.forEach { user in
            totalRelationships += user.relationships.count
            uniqueInterests.formUnion(user.interests)
        }
        
        let stats = LoadingStatistics(
            usersLoaded: users.count,
            totalRelationships: totalRelationships,
            uniqueInterests: uniqueInterests.count,
            loadingTime: loadingTime,
            timestamp: Date(),
            sourceFileName: fileName
        )
        
        queue.async(flags: .barrier) {
            loadingStatistics[fileName] = stats
        }
        
        #if DEBUG
        print("✅ Graph loaded: \(users.count) users, \(totalRelationships) relationships in \(String(format: "%.3f", loadingTime))s")
        #endif
        
        return graph
    }

    static func validateGraph(_ graph: KnowledgeGraph) -> [String] {
        var errors: [String] = []
        
        graph.users.forEach { userId, user in
            // Check for broken relationships
            user.relationships.forEach { relationship in
                if graph.getUser(by: relationship.targetUserId) == nil {
                    errors.append("User \(userId) has relationship to non-existent user \(relationship.targetUserId)")
                }
            }
            
            // Check for self-relationships
            if user.relationships.contains(where: { $0.targetUserId == userId }) {
                errors.append("User \(userId) has a self-relationship")
            }
        }
        
        return errors
    }
}
