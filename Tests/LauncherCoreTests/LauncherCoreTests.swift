import Foundation
import Testing
@testable import LauncherCore

@Test func arithmetic() {
    #expect(Calculator.evaluate("2 + 3 * 4") == .success("14"))
    #expect(Calculator.evaluate(" (2 + 3) × 4 ÷ 2 ") == .success("10"))
    #expect(Calculator.evaluate("0,1 + 0.2") == .success("0,3"))
    #expect(Calculator.evaluate("250 * 12%") == .success("30"))
    #expect(Calculator.evaluate("5/2") == .success("2,5"))
    #expect(Calculator.evaluate("-2^2") == .success("-4"))
    #expect(Calculator.evaluate("2^3^2") == .success("512"))
    #expect(Calculator.evaluate("2^-2") == .success("0,25"))
}

@Test func incompleteAndUnsafeInput() {
    for input in ["4+", "2+()", "(3*2", "2..2+1", "3 2+1", "1 + .", "2^0.5"] {
        #expect(Calculator.evaluate(input) == .failure(.invalid))
    }
    #expect(Calculator.evaluate("4/(3-3)") == .failure(.zero))
    #expect(Calculator.evaluate("2^999999") == .failure(.range))
    #expect(Calculator.evaluate(String(repeating: "-", count: 300) + "1") == .failure(.range))
    #expect(Calculator.evaluate("1Password") == nil)
    #expect(Calculator.evaluate("123") == nil)
    #expect(Calculator.evaluate("") == nil)
}

@Test func matchingAndRanking() {
    let apps = ["MailMate", "Mail", "Visual Studio Code", "Kalender", "Bücher"].map {
        Application(name: $0, url: URL(filePath: "/Applications/\($0).app"))
    }
    #expect(AppIndex.search("mail", in: apps, recent: [apps[0].url.path]).first?.name == "Mail")
    #expect(AppIndex.search("vsc", in: apps).first?.name == "Visual Studio Code")
    #expect(AppIndex.search("kldr", in: apps).first?.name == "Kalender")
    #expect(AppIndex.search("buch", in: apps).first?.name == "Bücher")
    #expect(AppIndex.search("xyz", in: apps).isEmpty)
    #expect(AppIndex.search("", in: apps, recent: [apps.last!.url.path]).first?.name == "Bücher")
}

@Test func macOSApps() {
    let apps = AppIndex.scan(in: [URL(filePath: "/System/Applications")])
    let calculator = AppIndex.search("Calculator", in: apps).first
    #expect(calculator?.identifier == "com.apple.calculator")
    #expect(apps.contains { $0.identifier == "com.apple.Terminal" })
    #expect(!apps.contains { $0.url.path.contains(".app/Contents/") })
}

@Test func safariSymlink() throws {
    let path = "/Applications/Safari.app"
    try #require(FileManager.default.fileExists(atPath: path))
    let apps = AppIndex.scan(in: [URL(filePath: "/Applications")])
    #expect(AppIndex.search("Safari", in: apps).first?.url.path == path)
}

@Test func resultOrderAndUnicode() {
    let names = ["Blue Sky", "Blue Sea", "Blueberry", "Dark Blue", "Büro", "東京", "Straße", "Maßstab"]
    let apps = names.map { Application(name: $0, url: URL(filePath: "/Applications/\($0).app")) }
    #expect(AppIndex.search("bl", in: apps).map(\.name) == ["Blue Sky", "Blue Sea", "Blueberry", "Dark Blue"])
    #expect(AppIndex.search("bs", in: apps, recent: [apps[1].url.path]).map(\.name) == ["Blue Sea", "Blue Sky"])
    #expect(AppIndex.search(" B Ü R O ", in: apps).first?.name == "Büro")
    #expect(AppIndex.search("京", in: apps).first?.name == "東京")
    #expect(AppIndex.search("strasse", in: apps).first?.name == "Straße")
    #expect(AppIndex.search(" ", in: apps) == apps)
}

@Test func localizedAndFileNameMatches() {
    let app = Application(name: "Vorschau", url: URL(filePath: "/Applications/Preview.app"))
    for query in ["Preview", "prvw", "Vorschau", "vor", "Vrsch"] {
        #expect(AppIndex.search(query, in: [app]) == [app])
    }
}
