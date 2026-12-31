import Foundation
import Testing
@testable import VozKey

struct NoticeTests {
    @Test func readsTheLinkTheMacSends() throws {
        let url = try #require(URL(string: "vozkey://aviso?id=a1&titulo=Agente&texto=Tests%20en%20verde"))
        #expect(Notice(url: url) == Notice(id: "a1", title: "Agente", body: "Tests en verde"))
    }

    @Test func carriesTheAgentWhoseChatItOpens() throws {
        let url = try #require(URL(string: "vozkey://aviso?texto=Listo&agente=piepi%2Ft3"))
        #expect(Notice(url: url)?.agent == "piepi/t3")
        #expect(Notice(url: try #require(URL(string: "vozkey://aviso?texto=Listo")))?.agent == nil)
    }

    @Test func titleDefaultsToVozKey() throws {
        let url = try #require(URL(string: "vozkey://aviso?texto=Hola"))
        #expect(Notice(url: url)?.title == "VozKey")
        #expect(Notice(url: url)?.body == "Hola")
    }

    @Test func ignoresOtherLinksAndEmptyText() throws {
        #expect(Notice(url: try #require(URL(string: "vozkey://spotify-callback?code=x"))) == nil)
        #expect(Notice(url: try #require(URL(string: "vozkey://aviso?texto="))) == nil)
        #expect(Notice(url: try #require(URL(string: "https://aviso?texto=Hola"))) == nil)
    }
}
