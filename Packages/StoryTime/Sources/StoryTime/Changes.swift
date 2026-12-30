import ProjectModel
import StoryMemory

/// What the author is thinking of changing. Nothing here touches the text.
struct Changes: Hashable, Sendable {
    var anchors: [WorldID: StoryDate] = [:]
    var dates: [TimeExpression.ID: StoryDate] = [:]
    var ages: [TimeExpression.ID: Int] = [:]
}
