/// A library source that stays off unless the player grants its declared capabilities.
public struct ShelfConnector: Sendable {
    public enum Permission: String, CaseIterable, Sendable { case network, readLibrary, storeBuilds }

    public let id: String
    public let hosts: [String]
    public let permissions: Set<Permission>
    let open: @Sendable () async throws(ShelfError) -> any ShelfSource
    let forget: @Sendable () async throws(ShelfError) -> Void

    public init(id: String, hosts: [String], permissions: Set<Permission>,
                open: @escaping @Sendable () async throws(ShelfError) -> any ShelfSource,
                forget: @escaping @Sendable () async throws(ShelfError) -> Void) {
        self.id = id
        self.hosts = hosts
        self.permissions = permissions
        self.open = open
        self.forget = forget
    }
}

public protocol ShelfChoices: Sendable {
    func permissions(of connector: String) -> Set<String>?
    func set(_ permissions: Set<String>?, of connector: String)
}

public struct ShelfConnectors: Sendable {
    public let all: [ShelfConnector]
    let choices: any ShelfChoices

    public init(_ all: [ShelfConnector], choices: any ShelfChoices) {
        self.all = all
        self.choices = choices
    }

    public func isOn(_ id: String) -> Bool {
        guard let connector = connector(id), let granted = choices.permissions(of: id) else { return false }
        return Set(connector.permissions.map(\.rawValue)).isSubset(of: granted)
    }

    public func turnOn(_ id: String, granting permissions: Set<ShelfConnector.Permission>) throws(ShelfError) {
        guard let connector = connector(id), connector.permissions.isSubset(of: permissions) else { throw .sourceOff }
        // A permission this version did not declare cannot count as consent in a later version.
        choices.set(Set(connector.permissions.map(\.rawValue)), of: id)
    }

    /// Off first: a failure to forget the credential never leaves the source on.
    public func turnOff(_ id: String) async throws(ShelfError) {
        choices.set(nil, of: id)
        try await connector(id)?.forget()
    }

    public func source(_ id: String) async throws(ShelfError) -> any ShelfSource {
        guard isOn(id), let connector = connector(id) else { throw .sourceOff }
        let source = try await connector.open()
        guard isOn(id) else { throw .sourceOff }
        return source
    }

    private func connector(_ id: String) -> ShelfConnector? { all.first { $0.id == id } }
}
