// ConsoleReplayTests.swift
//
// Replayed console output must not ask the terminal anything.

import Foundation
import Testing

@testable import LabCore

@Suite struct ConsoleReplayTests {
    static func filter(_ text: String) -> String {
        String(decoding: ConsoleReplay.removingQueries(Data(text.utf8)), as: UTF8.self)
    }

    @Test func systemdTerminalSizeProbeIsRemoved() {
        // What systemd writes on a serial console at boot to measure it.
        let probe = "\u{1B}7\u{1B}[32766;32766H\u{1B}[6n\u{1B}8"
        #expect(
            Self.filter("boot\r\n\(probe)server1 login: ") == "boot\r\n\u{1B}7\u{1B}[32766;32766H\u{1B}8server1 login: "
        )
    }

    @Test func queriesAreRemoved() {
        let queries = [
            "\u{1B}[6n", "\u{1B}[5n", "\u{1B}[?6n",  // status and cursor position
            "\u{1B}[c", "\u{1B}[>c", "\u{1B}[0c",  // device attributes
            "\u{1B}[18t", "\u{1B}[14t",  // window size reports
            "\u{1B}[?2004$p",  // DECRQM
            "\u{1B}[?u",  // keyboard protocol query
            "\u{1B}]11;?\u{07}", "\u{1B}]4;1;?\u{1B}\\",  // color queries
            "\u{1B}P$qm\u{1B}\\",  // DECRQSS
            "\u{1B}Z", "\u{05}",  // DECID, ENQ
        ]
        for query in queries {
            #expect(Self.filter("a\(query)b") == "ab", "\(query.debugDescription)")
        }
    }

    @Test func displaySequencesAreKept() {
        let kept = [
            "\u{1B}[1;31mred\u{1B}[0m",  // colors
            "\u{1B}[2J\u{1B}[H",  // clear and home
            "\u{1B}[?25l\u{1B}[?25h",  // cursor visibility
            "\u{1B}[?2004h",  // bracketed paste on
            "\u{1B}]0;title\u{07}",  // window title
            "\u{1B}]8;;https://example.com\u{1B}\\link\u{1B}]8;;\u{1B}\\",  // hyperlink
            "\u{1B}7\u{1B}8\u{1B}(B",  // save, restore, charset
            "plain text, tabs\tand UTF-8: \u{00E9}\u{4E2D}",
        ]
        for text in kept {
            #expect(Self.filter(text) == text, "\(text.debugDescription)")
        }
    }

    @Test func truncatedSequenceAtTheEndIsDropped() {
        #expect(Self.filter("login: \u{1B}[6") == "login: ")
        #expect(Self.filter("login: \u{1B}") == "login: ")
        #expect(Self.filter("x\u{1B}]11;") == "x")
    }
}
