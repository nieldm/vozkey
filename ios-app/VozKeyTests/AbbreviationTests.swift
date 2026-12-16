import Testing
@testable import VozKey

struct AbbreviationTests {
    let email = Abbreviation(phrases: ["mi email", "mi correo"], text: "yo@example.com")

    @Test func middleAndEnd() {
        #expect(Abbreviation.expand("Escríbeme a mi email por favor", [email]) == "Escríbeme a yo@example.com por favor")
        #expect(Abbreviation.expand("Mi Correo.", [email]) == "yo@example.com.")
    }

    @Test func severalAndAccents() {
        let home = Abbreviation(phrases: ["mi dirección"], text: "Calle 1")
        #expect(Abbreviation.expand("mi email y mi direccion", [email, home]) == "yo@example.com y Calle 1")
    }

    @Test func wholeWordsOnly() {
        #expect(Abbreviation.expand("tumi emails", [email]) == "tumi emails")
    }

    @Test func templateCharactersAreLiteral() {
        let money = Abbreviation(phrases: ["precio"], text: "$10 \\1")
        #expect(Abbreviation.expand("el precio", [money]) == "el $10 \\1")
    }
}
