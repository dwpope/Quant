import Foundation
import Testing
import UserNotifications
@testable import QuantWatch_Watch_App

/// "How alert are you?" and "Eating?" on the app's own screen (2026-12-07). With the app open, the
/// system gives them only a banner, which Dave misses; none of the four prompts on 12-03 was answered.
@MainActor
struct QuestionOnScreenTests {

    private let now = Date(timeIntervalSince1970: 1_796_000_000)

    private func delegate() -> WatchSessionDelegate { WatchSessionDelegate(activatesSession: false) }

    @Test func aPrompt_goesOnScreen() {
        let watch = delegate()
        watch.receiveAlertnessPrompt(open: true, id: 5, withTest: true, sentAt: now.timeIntervalSince1970, now: now)
        #expect(watch.questionOnScreen?.kind == .alertness(withTest: true))
        #expect(watch.questionOnScreen?.id == 5)
        #expect(watch.questionOnScreen?.answered == nil)
    }

    @Test func aRating_saysWhatHappensNext() {
        let watch = delegate()
        watch.receiveAlertnessPrompt(open: true, id: 5, withTest: true, sentAt: now.timeIntervalSince1970, now: now)
        _ = watch.rateFromTiles(.fading, at: now.addingTimeInterval(20))
        #expect(watch.questionOnScreen?.answered == "Test ready on your phone")
        watch.questionOnScreenDone(id: 5)
        #expect(watch.questionOnScreen == nil)
    }

    @Test func thePhoneClosingIt_takesItOff() {
        let watch = delegate()
        watch.receiveAlertnessPrompt(open: true, id: 5, withTest: false, sentAt: now.timeIntervalSince1970, now: now)
        watch.receiveAlertnessPrompt(open: false, id: 5, withTest: false, sentAt: now.timeIntervalSince1970,
                                     now: now.addingTimeInterval(300))
        #expect(watch.questionOnScreen == nil)
    }

    @Test func aLatePrompt_isNeverShown() {
        let watch = delegate()
        watch.receiveAlertnessPrompt(open: true, id: 5, withTest: false, sentAt: now.timeIntervalSince1970,
                                     now: now.addingTimeInterval(200))
        #expect(watch.questionOnScreen == nil)
    }

    @Test func doneForAnOlderQuestion_leavesTheNewOne() {
        let watch = delegate()
        watch.receiveAlertnessPrompt(open: true, id: 5, withTest: false, sentAt: now.timeIntervalSince1970, now: now)
        watch.receiveEatingQuestion(open: true, id: 9, sentAt: now.timeIntervalSince1970, now: now)
        watch.questionOnScreenDone(id: 5)
        #expect(watch.questionOnScreen?.id == 9)
    }

    @Test func eating_goesOnScreen_andNoIsLogged() {
        let watch = delegate()
        watch.receiveEatingQuestion(open: true, id: 9, sentAt: now.timeIntervalSince1970, now: now)
        #expect(watch.questionOnScreen?.kind == .eating)
        watch.answerEatingFromScreen(.no, id: 9, at: now.addingTimeInterval(10))
        #expect(watch.questionOnScreen?.answered == "Logged")
    }

    @Test func aQuestion_takesTheScreenFromANudge() {
        let watch = delegate()
        watch.showNudge(body: "Sit back", arrivedAt: now, onScreen: true)
        watch.receiveEatingQuestion(open: true, id: 9, sentAt: now.timeIntervalSince1970, now: now)
        #expect(watch.nudgeOnScreen == nil, "else the old nudge comes back once the question goes")
    }

    @Test func withTheAppOpen_theyAreNotAlsoABanner() {
        #expect(NudgeMessage.presentationOptions(forIdentifier: AlertnessRemote.notificationIdentifier) == [.list])
        #expect(NudgeMessage.presentationOptions(forIdentifier: EatingRemote.notificationIdentifier) == [.list])
    }
}
