import Foundation
import Testing
import UserNotifications
@testable import QuantWatch_Watch_App

/// The alertness rating on the wrist (2026-12-02). The dictionaries are the golden copies the
/// phone's `AlertnessWatchTests` assert.
struct AlertnessRemoteTests {

    @Test func theCategoryHasTheFourRatings_inOrder_withoutOpeningTheApp() {
        let category = AlertnessRemote.category
        #expect(category.identifier == "alertness")
        #expect(category.actions.map(\.identifier) == ["sharp", "ok", "fading", "sleepy"])
        #expect(category.actions.map(\.title) == ["Sharp", "OK", "Fading", "Sleepy"])
        #expect(category.actions.allSatisfy { !$0.options.contains(.foreground) })
    }

    @Test func theRatingsMatchThePhonesNames() {
        #expect(WatchRating.allCases.map(\.rawValue) == ["sharp", "ok", "fading", "sleepy"])
        #expect(WatchRating.allCases.map(\.title) == ["Sharp", "OK", "Fading", "Sleepy"])
    }

    @Test func readsThePhonesPrompt() {
        let message: [String: Any] = ["type": "alertnessPrompt", "open": true, "id": 1_795_770_000.5,
                                      "withTest": true, "sentAt": 1_795_770_001.25]
        let prompt = AlertnessRemote.prompt(from: message)
        #expect(prompt?.open == true)
        #expect(prompt?.id == 1_795_770_000.5)
        #expect(prompt?.withTest == true)
        #expect(prompt?.sentAt == 1_795_770_001.25)
        #expect(AlertnessRemote.prompt(from: ["type": "alertnessPrompt", "open": true, "id": 1.0]) == nil)
        #expect(AlertnessRemote.prompt(from: ["type": "seatQuestion", "open": true, "id": 1.0,
                                              "withTest": true, "sentAt": 1.0]) == nil)
    }

    @Test func aPromptIsTooLateOnlyAfter120Seconds() {
        let sent: TimeInterval = 1_795_770_000
        #expect(!AlertnessRemote.isTooLate(sentAt: sent, now: sent + 120))
        #expect(AlertnessRemote.isTooLate(sentAt: sent, now: sent + 121))
    }

    @Test func theRatingMessage_carriesIdAndTapTime() {
        let at = Date(timeIntervalSince1970: 1_795_770_010.5)
        #expect(AlertnessRemote.ratingMessage(.fading, id: 5, at: at) as NSDictionary
                == ["type": "alertnessRating", "rating": "fading", "id": 5.0, "at": 1_795_770_010.5] as NSDictionary)
    }

    @Test func aSelfStartedRating_hasNoId() {
        let at = Date(timeIntervalSince1970: 1_795_770_010.5)
        #expect(AlertnessRemote.ratingMessage(.sharp, id: nil, at: at) as NSDictionary
                == ["type": "alertnessRating", "rating": "sharp", "at": 1_795_770_010.5] as NSDictionary)
    }

    @Test func theEatingMark_isAMarkMessage() {
        let at = Date(timeIntervalSince1970: 1_795_770_010.5)
        #expect(AlertnessRemote.eatingMessage(at: at) as NSDictionary
                == ["type": "mark", "what": "eating", "at": 1_795_770_010.5] as NSDictionary)
    }

    @Test func theDroppedMessage() {
        #expect(AlertnessRemote.droppedMessage(id: 5, lateBy: 61.5) as NSDictionary
                == ["type": "alertnessDropped", "id": 5.0, "lateBy": 61.5] as NSDictionary)
    }

    @Test func afterRating_saysWhatHappensNext() {
        #expect(AlertnessRemote.afterRating(withTest: true) == "Test ready on your phone")
        #expect(AlertnessRemote.afterRating(withTest: false) == "Logged")
    }

    @Test func theNotificationContent() {
        let content = NudgeMessage.alertnessPromptContent(id: 7.5, withTest: true)
        #expect(content.categoryIdentifier == "alertness")
        #expect(content.title == "How alert are you?")
        #expect(content.userInfo["id"] as? Double == 7.5)
        #expect(content.userInfo["withTest"] as? Bool == true)
    }

    @Test func theAnsweredNotification_hasABodyAndNoActions() {
        let content = NudgeMessage.alertnessAnsweredContent(id: 7.5, withTest: false)
        #expect(content.body == "Logged")
        #expect(content.categoryIdentifier == "")
    }

    @Test func thePromptShowsAsABannerWithTheAppOpen() {
        #expect(NudgeMessage.presentationOptions(forIdentifier: AlertnessRemote.notificationIdentifier)
                == [.banner, .list])
    }

    @Test func closedPrompts_blockALateOpen() {
        var closed = AlertnessRemote.ClosedPrompts()
        closed.noteClosed(5.5)
        #expect(closed.isClosed(5.5))
        #expect(!closed.isClosed(9))
    }
}

/// What the Watch does with each prompt message, and in what order (2026-12-02).
struct AlertnessPromptActionTests {
    private let sent: TimeInterval = 1_000

    private func act(open: Bool, id: TimeInterval = 5, late: TimeInterval = 10,
                     closed: inout AlertnessRemote.ClosedPrompts) -> AlertnessRemote.PromptAction {
        AlertnessRemote.action(open: open, id: id, sentAt: sent, now: sent + late, closed: &closed)
    }

    @Test func aFreshOpen_posts() {
        var closed = AlertnessRemote.ClosedPrompts()
        #expect(act(open: true, closed: &closed) == .post)
    }

    @Test func anOpenAt120s_posts_andAt121s_isDroppedWithHowLate() {
        var closed = AlertnessRemote.ClosedPrompts()
        #expect(act(open: true, late: 120, closed: &closed) == .post)
        #expect(act(open: true, id: 6, late: 121, closed: &closed) == .drop(lateBy: 121))
    }

    @Test func aDroppedOpen_isNotDroppedTwice() {
        var closed = AlertnessRemote.ClosedPrompts()
        #expect(act(open: true, late: 200, closed: &closed) == .drop(lateBy: 200))
        #expect(act(open: true, late: 201, closed: &closed) == .ignore)
    }

    @Test func aClose_removes_andAQueuedOpenAfterItPostsNothing() {
        var closed = AlertnessRemote.ClosedPrompts()
        #expect(act(open: false, closed: &closed) == .remove)
        #expect(act(open: true, closed: &closed) == .ignore)
        #expect(act(open: true, id: 9, closed: &closed) == .post, "another prompt is unaffected")
    }

    @Test func closedPrompts_keepOnlyTheEightMostRecent() {
        var closed = AlertnessRemote.ClosedPrompts()
        for id in 1...9 { closed.noteClosed(TimeInterval(id)) }
        #expect(!closed.isClosed(1), "the oldest is forgotten")
        #expect(closed.isClosed(2))
        #expect(closed.isClosed(9))
        closed.noteClosed(9)
        #expect(closed.isClosed(2), "a repeat doesn't evict")
    }
}

/// The prompt open on the Watch, which a tile rating answers (2026-12-02 fix wave): a rating from
/// the tiles while a prompt was open used to go as self-started, unlinked to it.
struct AlertnessOpenPromptTests {
    private let at = Date(timeIntervalSince1970: 1_000)
    private let open = AlertnessRemote.OpenPrompt(id: 900, withTest: true, sentAt: 905)

    @Test func withAPromptOpen_aTileRatingAnswersIt() {
        let rating = AlertnessRemote.tileRating(.fading, open: open, at: at)
        #expect(rating.message as NSDictionary
                == ["type": "alertnessRating", "rating": "fading", "id": 900.0, "at": 1_000.0] as NSDictionary)
        #expect(rating.answers == open)
        #expect(rating.says == "Test ready on your phone")
    }

    @Test func aPromptWithoutATest_saysLogged() {
        let noTest = AlertnessRemote.OpenPrompt(id: 900, withTest: false, sentAt: 905)
        #expect(AlertnessRemote.tileRating(.ok, open: noTest, at: at).says == "Logged")
    }

    @Test func withNoPromptOpen_aTileRatingIsSelfStarted() {
        let rating = AlertnessRemote.tileRating(.sharp, open: nil, at: at)
        #expect(rating.message as NSDictionary
                == ["type": "alertnessRating", "rating": "sharp", "at": 1_000.0] as NSDictionary)
        #expect(rating.answers == nil)
        #expect(rating.says == nil)
    }

    /// The phone closes a prompt 5 minutes after sending it: a rating then would be late.
    @Test func aPromptFiveMinutesOld_isNoLongerAnswered() {
        let old = AlertnessRemote.OpenPrompt(id: 600, withTest: true, sentAt: 700)
        #expect(AlertnessRemote.tileRating(.ok, open: old, at: Date(timeIntervalSince1970: 999)).answers == old)
        #expect(AlertnessRemote.tileRating(.ok, open: old, at: Date(timeIntervalSince1970: 1_000)).answers == nil)
    }

    @Test func aPost_opensIt_andACloseOrDropOfThatPrompt_endsIt() {
        let posted = AlertnessRemote.openPrompt(after: .post, id: 900, withTest: true, sentAt: 905, current: nil)
        #expect(posted == open)
        #expect(AlertnessRemote.openPrompt(after: .remove, id: 900, withTest: true, sentAt: 905, current: open) == nil)
        #expect(AlertnessRemote.openPrompt(after: .drop(lateBy: 130), id: 900, withTest: true, sentAt: 905,
                                           current: open) == nil)
        #expect(AlertnessRemote.openPrompt(after: .remove, id: 5, withTest: true, sentAt: 905, current: open) == open,
                "another prompt's close leaves it")
        #expect(AlertnessRemote.openPrompt(after: .ignore, id: 900, withTest: true, sentAt: 905, current: open) == open)
    }
}

/// How a rating, Eating or a mark leaves for the phone (2026-12-02 fix wave): a rating from a
/// notification button could be lost when watchOS woke the app to take it.
struct AlertnessDeliveryTests {

    @Test func beforeTheSessionIsActivated_itsHeld() {
        #expect(AlertnessRemote.delivery(activated: false, reachable: true, appState: "active") == .hold)
        #expect(AlertnessRemote.delivery(activated: false, reachable: false, appState: "background") == .hold)
    }

    @Test func inFront_withThePhoneListening_itGoesStraight() {
        #expect(AlertnessRemote.delivery(activated: true, reachable: true, appState: "active") == .message)
    }

    @Test func inFront_withThePhoneNotListening_itsQueued() {
        #expect(AlertnessRemote.delivery(activated: true, reachable: false, appState: "active") == .queue)
    }

    /// A background wake can end before a straight send is delivered: queued only, never both.
    @Test func notInFront_itsAlwaysQueued() {
        #expect(AlertnessRemote.delivery(activated: true, reachable: true, appState: "background") == .queue)
        #expect(AlertnessRemote.delivery(activated: true, reachable: true, appState: "inactive") == .queue)
    }
}
