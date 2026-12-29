import XCTest
@testable import CastawayEngine

final class ScriptTests: XCTestCase {
    private func reel(_ build: (inout ByteWriter) -> Void) throws -> Reel {
        var writer = ByteWriter()
        build(&writer)
        return try Reel(name: "TEST.TTM", script: writer.bytes, titles: [:], statedFrameCount: 0)
    }

    private func screenplay(_ build: (inout ByteWriter) -> Void) throws -> Screenplay {
        var writer = ByteWriter()
        build(&writer)
        return try Screenplay(name: "TEST.ADS", reels: [(1, "TEST.TTM")], script: writer.bytes, titles: [:])
    }

    func testFramesSectionsAndJumps() throws {
        let reel = try reel {
            $0.word(0x1061, 0, 0x0FF0) // before the first section
            $0.word(0x1111, 4, 0x1021, 7, 0xA504, 1, -2, 3, 0, 0x0FF0)
            $0.word(0x1101, 9, 0x0FF0)
            $0.word(0x1201, 9, 0x0FF0)
            $0.word(0x1111, 5, 0x1201, 5, 0x0FF0)
            $0.word(0x1111, 6, 0x0FF0)
            $0.word(0x1111, 7, 0x0110, 0x0FF0)
        }
        XCTAssertEqual(reel.frames.count, 7)
        XCTAssertEqual(reel.firstFrame(of: 4), 1)
        XCTAssertEqual(reel.frames[1].pace, .fixed(7))
        XCTAssertEqual(reel.frames[1].cues, [.sprite(x: 1, y: -2, number: 3, slot: 0, mirrored: false)])
        XCTAssertEqual(reel.frames[3].follow, .jump(to: 2))
        XCTAssert(reel.holdsStill(at: 4))
        XCTAssertEqual(reel.frames[5].follow, .end, "a section stops where the next one starts")
        XCTAssertEqual(reel.frames[6].follow, .end)
    }

    func testTextIsPaddedToAnEvenLength() throws {
        let reel = try reel {
            $0.word(0x1111, 1, 0xF02F)
            $0.text("AB.BMP", width: 8)
            $0.word(0xF02F)
            $0.text("ABC.BMP", width: 8)
            $0.word(0x0FF0)
        }
        XCTAssertEqual(reel.frames[0].cues, [.loadSprites("AB.BMP"), .loadSprites("ABC.BMP")])
    }

    func testBlocksNestAndConditionsJoin() throws {
        let play = try screenplay {
            $0.word(1)
            $0.word(0x1350, 1, 2, 0x1430, 0x1360, 1, 3)
            $0.word(0x3010, 0x2005, 1, 4, 0, 5, 0x3020, 2, 0x30FF)
            $0.word(0x1370, 1, 4, 0xF010, -1, 0x1510)
            $0.word(0x1510, 0xFFFF)
        }
        let two = SectionRef(slot: 1, section: 2), three = SectionRef(slot: 1, section: 3)
        let four = SectionRef(slot: 1, section: 4)
        XCTAssertEqual(play.parts[0].steps, [
            .when(.init(first: .justFinished(two), more: [.init(joint: .or, test: .notRunning(three))]), [
                .chooseOne([.init(action: .start(four, .times(1)), weight: 5), .init(action: .nothing, weight: 2)]),
                .when(.init(first: .running(four)), [.act(.endThisPart)]),
            ]),
        ])
    }

    func testUnreadableRulesAreAnError() {
        XCTAssertThrowsError(try screenplay { $0.word(1, 0x1350, 1, 2) })
        XCTAssertThrowsError(try screenplay { $0.word(1, 0x4242, 0xFFFF) })
        XCTAssertThrowsError(try screenplay { writer in
            writer.word(1)
            for _ in 0..<1000 { writer.word(0x1330, 1, 1) }
        })
    }

    func testJohnnyFacesTheWayHeWalks() {
        let start = Point(x: 100, y: 100)
        XCTAssertEqual(Facing(from: start, to: Point(x: 200, y: 101)), .east)
        XCTAssertEqual(Facing(from: start, to: Point(x: 200, y: 70)), .northeast)
        XCTAssertEqual(Facing(from: start, to: Point(x: 95, y: 150)), .south)
        XCTAssertEqual(Facing(from: start, to: Point(x: 20, y: 130)), .southwest)
        XCTAssertEqual(Facing.north.turn(to: .northwest), -1)
        XCTAssertEqual(Facing.west.turn(to: .north), 2)
    }

    func testEveryWalkEndsOnItsGoalAndStaysOnTheIsland() {
        var dice = Dice(seed: 1)
        for start in Place.allCases {
            for goal in Place.allCases where goal != start {
                for (route, _) in start.routes(to: goal) {
                    let poses = Walker.walk(along: route, facing: .south, dice: &dice).poses
                    XCTAssertEqual(poses.last?.feet, goal.feet)
                    var feet = start.feet
                    for pose in poses {
                        XCTAssertLessThan(abs(pose.feet.x - feet.x), 15)
                        XCTAssertLessThan(abs(pose.feet.y - feet.y), 15)
                        feet = pose.feet
                    }
                }
            }
        }
        XCTAssertEqual(Place.a.routes(to: .d)[0].places.count, 3, "never straight from A to D")
    }
}
