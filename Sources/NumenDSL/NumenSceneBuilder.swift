/// Result builder for composing scene content declaratively.
///
/// Usage:
/// ```swift
/// NumenScene {
///     Sphere(radius: 0.2, color: .blue)
///         .position(x: 0, y: 1, z: 0)
///     Box(size: 0.5, color: .red)
/// }
/// ```
@resultBuilder
public struct NumenSceneBuilder {
    /// Build a single piece of content.
    public static func buildBlock(_ components: any NumenContent...) -> AnyContentGroup {
        AnyContentGroup(components)
    }

    /// Build from an array of content.
    public static func buildArray(_ components: [AnyContentGroup]) -> AnyContentGroup {
        var collector = SceneCollector()
        for group in components {
            group.collect(into: &collector)
        }
        return AnyContentGroup(descriptors: collector.entities)
    }

    /// Support for `if` statements.
    public static func buildOptional(_ component: AnyContentGroup?) -> AnyContentGroup {
        component ?? AnyContentGroup(descriptors: [])
    }

    /// Support for `if-else` (first branch).
    public static func buildEither(first component: AnyContentGroup) -> AnyContentGroup {
        component
    }

    /// Support for `if-else` (second branch).
    public static func buildEither(second component: AnyContentGroup) -> AnyContentGroup {
        component
    }

    /// Support for `for-in` loops.
    public static func buildExpression(_ expression: any NumenContent) -> AnyContentGroup {
        var collector = SceneCollector()
        expression.collect(into: &collector)
        return AnyContentGroup(descriptors: collector.entities)
    }

    /// Support empty blocks.
    public static func buildBlock() -> AnyContentGroup {
        AnyContentGroup(descriptors: [])
    }
}

/// Wrapper for multiple content items produced by the builder.
public struct ContentGroup<Content: NumenContent>: NumenContent {
    let contents: [Content]

    public init(_ contents: [Content]) {
        self.contents = contents
    }

    public func collect(into collector: inout SceneCollector) {
        for content in contents {
            content.collect(into: &collector)
        }
    }
}

/// Type-erased content group that stores pre-collected descriptors.
public struct AnyContentGroup: NumenContent {
    private let descriptors: [EntityDescriptor]

    public init<Content: NumenContent>(_ contents: [Content]) {
        var collector = SceneCollector()
        for content in contents {
            content.collect(into: &collector)
        }
        self.descriptors = collector.entities
    }

    /// Init for existential arrays (from result builders producing [any NumenContent])
    public init(_ contents: [any NumenContent]) {
        var collector = SceneCollector()
        for content in contents {
            content.collect(into: &collector)
        }
        self.descriptors = collector.entities
    }

    /// Init from pre-collected descriptors (used internally).
    public init(descriptors: [EntityDescriptor]) {
        self.descriptors = descriptors
    }

    public func collect(into collector: inout SceneCollector) {
        for descriptor in descriptors {
            collector.addEntity(descriptor)
        }
    }
}

/// ForEach for iterating over collections in the DSL.
public struct ForEach<Data: RandomAccessCollection, Content: NumenContent>: NumenContent
where Data.Element: Identifiable, Data: Sendable, Data.Element: Sendable {
    let data: Data
    let content: @Sendable (Data.Element) -> Content

    public init(_ data: Data, @NumenSceneBuilder content: @escaping @Sendable (Data.Element) -> Content) {
        self.data = data
        self.content = content
    }

    public func collect(into collector: inout SceneCollector) {
        for element in data {
            content(element).collect(into: &collector)
        }
    }
}

/// ForEach variant for non-Identifiable data using index.
public struct ForEachIndexed<Content: NumenContent>: NumenContent {
    let count: Int
    let content: @Sendable (Int) -> Content

    public init(_ range: Range<Int>, @NumenSceneBuilder content: @escaping @Sendable (Int) -> Content) {
        self.count = range.count
        self.content = { content(range.lowerBound + $0) }
    }

    public func collect(into collector: inout SceneCollector) {
        for index in 0..<count {
            content(index).collect(into: &collector)
        }
    }
}
