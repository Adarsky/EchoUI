import Foundation

struct DataUsagePoint {
    let botID: UUID
    let bot: BotModel?
    let date: Date
    let byteCount: Int
    let isUser: Bool

    static func makePoints(
        bots: [BotModel], histories: [ChatHistory], in period: ClosedRange<Date> = .distantPast ... .distantFuture
    ) -> [DataUsagePoint] {
        let botsByID = Dictionary(uniqueKeysWithValues: bots.map { ($0.id, $0) })

        return histories.flatMap { history in
            history.messages.compactMap { message -> DataUsagePoint? in
                let date = message.timestamp ?? history.date
                guard period.contains(date) else { return nil }
                return DataUsagePoint(
                    botID: history.botID,
                    bot: botsByID[history.botID],
                    date: date,
                    byteCount: DataUsageEstimator.estimatedTrafficByteCount(for: message),
                    isUser: message.isUser
                )
            }
        }
    }
}
