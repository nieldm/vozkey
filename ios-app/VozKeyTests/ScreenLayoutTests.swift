import CoreGraphics
import Testing
@testable import VozKey

struct ScreenLayoutTests {
    @Test(arguments: [(402, false), (382, false), (669, false), (744, false), (820, true), (867, true), (1376, true)])
    func thePanelNeedsRoomForTwoColumns(width: Int, shown: Bool) {
        #expect(ScreenLayout.showsPanel(width: CGFloat(width)) == shown)
    }

    @Test(arguments: [820, 867, 1180, 1376])
    func bothColumnsKeepAnIPhonesWidth(width: Int) {
        let dictation = ScreenLayout.dictationWidth(in: CGFloat(width))
        #expect(dictation >= 390)
        #expect(CGFloat(width) - dictation >= 390)
    }

    @Test func theMandoTurnsOnlyWhereItDoesNotFitUpright() {
        #expect(ScreenLayout.turnsMando(CGSize(width: 402, height: 778)))    // iPhone
        #expect(ScreenLayout.turnsMando(CGSize(width: 382, height: 678)))    // Duo folded
        #expect(!ScreenLayout.turnsMando(CGSize(width: 669, height: 869)))   // Duo open, upright
        #expect(!ScreenLayout.turnsMando(CGSize(width: 867, height: 669)))   // Duo open, sideways
        #expect(!ScreenLayout.turnsMando(CGSize(width: 1180, height: 776)))  // iPad
    }

    @Test func theCallSplitsOnlySideways() {
        #expect(!ScreenLayout.splitsCall(CGSize(width: 402, height: 778)))
        #expect(!ScreenLayout.splitsCall(CGSize(width: 820, height: 1130)))
        #expect(ScreenLayout.splitsCall(CGSize(width: 867, height: 649)))
    }

    @Test(arguments: [(382, false), (402, false), (540, false), (669, true), (820, true), (1180, true)])
    func theChatGoesBesideTheListWhereBothFit(width: Int, beside: Bool) {
        #expect(ScreenLayout.splitsChats(width: CGFloat(width)) == beside)
        if beside { #expect(CGFloat(width) - ScreenLayout.chatListWidth(in: CGFloat(width)) >= 380) }
    }
}
