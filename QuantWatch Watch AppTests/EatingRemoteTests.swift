import Foundation
import Testing
import UserNotifications
@testable import QuantWatch_Watch_App

/// "Eating?" on the wrist (2026-12-02). The dictionaries are the golden copies the phone's
/// `EatingWatchTests` assert.
struct EatingRemoteTests {

    @Test func theCategoryHasYesAndNo_withoutOpeningTheApp() {
        let category = EatingRemote.category
        #expect(category.identifier == "eating")
        #expect(category.actions.map(\.identifier) == ["yes", "no"])
        #expect(category.actions.map(\.title) == ["Yes", "No"])
        #expect(category.actions.allSatisfy { !$0.options.contains(.foreground) })
    }

    @Test func readsThePhonesQuestion() {
        let question = EatingRemote.question(from: ["type": "eatingQuestion", "open": true,
                                                    "id": 1_795_770_000.5, "sentAt": 1_795_770_001.25])
        #expect(question?.open == true)
        #expect(question?.id == 1_795_770_000.5)
        #expect(question?.sentAt == 1_795_770_001.25)
        #expect(EatingRemote.question(from: ["type": "eatingQuestion", "open": true, "id": 1.0]) == nil)
        #expect(EatingRemote.question(from: ["type": "alertnessPrompt", "open": true, "id": 1.0,
                                             "sentAt": 1.0]) == nil)
    }

    @Test func theAnswerMessage_carriesIdAndTapTime() {
        let at = Date(timeIntervalSince1970: 1_795_770_010.5)
        #expect(EatingRemote.answerMessage(.yes, id: 5, at: at) as NSDictionary
                == ["type": "eatingAnswer", "answer": "yes", "id": 5.0, "at": 1_795_770_010.5] as NSDictionary)
        #expect(EatingRemote.answerMessage(.no, id: 5, at: at) as NSDictionary
                == ["type": "eatingAnswer", "answer": "no", "id": 5.0, "at": 1_795_770_010.5] as NSDictionary)
    }

    /// A question dropped as too late tells the phone (2026-12-02 fix wave), as the alertness
    /// prompt's drop does; the phone's `EatingWatchTests` read this copy.
    @Test func theDroppedMessage_goldenCopy() {
        #expect(EatingRemote.droppedMessage(id: 1_795_770_000.5, lateBy: 130.25) as NSDictionary
                == ["type": "eatingDropped", "id": 1_795_770_000.5, "lateBy": 130.25] as NSDictionary)
    }

    @Test func onlyADrop_tellsThePhone() {
        #expect(EatingRemote.phoneMessage(after: .drop(lateBy: 130), id: 5) as NSDictionary?
                == ["type": "eatingDropped", "id": 5.0, "lateBy": 130.0] as NSDictionary)
        for action in [EatingRemote.QuestionAction.post, .ignore, .remove] {
            #expect(EatingRemote.phoneMessage(after: action, id: 5) == nil)
        }
    }

    @Test func theNotificationContent() {
        let content = NudgeMessage.eatingQuestionContent(id: 7.5)
        #expect(content.categoryIdentifier == "eating")
        #expect(content.title == "Eating?")
        #expect(content.userInfo["id"] as? Double == 7.5)
    }

    @Test func theAnsweredNotification_saysLogged_withNoActions() {
        let content = NudgeMessage.eatingAnsweredContent(id: 7.5)
        #expect(content.title == "Eating?")
        #expect(content.body == "Logged")
        #expect(content.categoryIdentifier == "")
    }

    @Test func theQuestionShowsAsABannerWithTheAppOpen() {
        #expect(NudgeMessage.presentationOptions(forIdentifier: EatingRemote.notificationIdentifier)
                == [.banner, .list])
    }
}

/// What the Watch does with each question message (2026-12-02).
struct EatingQuestionActionTests {
    private let sent: TimeInterval = 1_000

    private func act(open: Bool, id: TimeInterval = 5, late: TimeInterval = 10,
                     closed: inout EatingRemote.ClosedQuestions) -> EatingRemote.QuestionAction {
        EatingRemote.action(open: open, id: id, sentAt: sent, now: sent + late, closed: &closed)
    }

    @Test func aFreshOpen_posts() {
        var closed = EatingRemote.ClosedQuestions()
        #expect(act(open: true, closed: &closed) == .post)
    }

    @Test func anOpenAt120s_posts_andAt121s_isDropped() {
        var closed = EatingRemote.ClosedQuestions()
        #expect(act(open: true, late: 120, closed: &closed) == .post)
        #expect(act(open: true, id: 6, late: 121, closed: &closed) == .drop(lateBy: 121))
        #expect(act(open: true, id: 6, late: 122, closed: &closed) == .ignore, "not dropped twice")
    }

    @Test func aClose_removes_andAQueuedOpenAfterItIsIgnored() {
        var closed = EatingRemote.ClosedQuestions()
        #expect(act(open: false, closed: &closed) == .remove)
        #expect(act(open: true, closed: &closed) == .ignore)
        #expect(act(open: true, id: 9, closed: &closed) == .post)
    }

    @Test func closedQuestions_keepOnlyTheEightMostRecent() {
        var closed = EatingRemote.ClosedQuestions()
        for id in 1...9 { closed.noteClosed(TimeInterval(id)) }
        #expect(!closed.isClosed(1))
        #expect(closed.isClosed(9))
    }
}

/// The question open on the Watch, which the Eating tile answers as Yes (2026-12-02).
struct EatingOpenQuestionTests {
    private let at = Date(timeIntervalSince1970: 1_000)
    private let open = EatingRemote.OpenQuestion(id: 900, sentAt: 905)

    @Test func withAQuestionOpen_theTileAnswersYesWithItsId() {
        let tap = EatingRemote.tileTap(open: open, at: at)
        #expect(tap.message as NSDictionary
                == ["type": "eatingAnswer", "answer": "yes", "id": 900.0, "at": 1_000.0] as NSDictionary)
        #expect(tap.answers == open)
    }

    @Test func withNoQuestionOpen_theTileSendsThePlainMark() {
        let tap = EatingRemote.tileTap(open: nil, at: at)
        #expect(tap.message as NSDictionary
                == ["type": "mark", "what": "eating", "at": 1_000.0] as NSDictionary)
        #expect(tap.answers == nil)
    }

    @Test func aQuestionFiveMinutesOld_isNoLongerAnswered() {
        let old = EatingRemote.OpenQuestion(id: 600, sentAt: 700)
        #expect(EatingRemote.tileTap(open: old, at: Date(timeIntervalSince1970: 999)).answers == old)
        #expect(EatingRemote.tileTap(open: old, at: Date(timeIntervalSince1970: 1_000)).answers == nil)
    }

    @Test func aPost_opensIt_andACloseOrDropOfThatQuestion_endsIt() {
        #expect(EatingRemote.openQuestion(after: .post, id: 900, sentAt: 905, current: nil) == open)
        #expect(EatingRemote.openQuestion(after: .remove, id: 900, sentAt: 905, current: open) == nil)
        #expect(EatingRemote.openQuestion(after: .drop(lateBy: 130), id: 900, sentAt: 905, current: open) == nil)
        #expect(EatingRemote.openQuestion(after: .remove, id: 5, sentAt: 905, current: open) == open)
        #expect(EatingRemote.openQuestion(after: .ignore, id: 900, sentAt: 905, current: open) == open)
    }
}
