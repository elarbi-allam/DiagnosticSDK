import Foundation

struct NetworkInteractionStart {
    let id: String
    let startedAt: Date
    let requestModel: RequestModel
    let screenName: String?
    let screenVisitId: Int?
}
