import Foundation

/// The running show. Tell it how much time has gone by, put its picture on the
/// screen and play the sounds it asks for.
///
/// It's not safe to use from two threads at once. `GameFiles` can be shared.
public final class Show {
    /// What came out of moving the show on.
    public struct Changes: Equatable, Sendable {
        public var isPictureNew = false
        /// Numbers of the sounds to play. A new one cuts off the one before.
        public var sounds: [Int] = []
    }

    /// The date and time zone the show goes by.
    public struct Clock {
        public var now: () -> Date
        public var calendar: Calendar

        /// The holidays are Gregorian dates, so that's the calendar to use.
        public init(calendar: Calendar = Calendar(identifier: .gregorian), now: @escaping () -> Date = Date.init) {
            self.now = now
            self.calendar = calendar
        }
    }

    /// More time than this between two calls counts as a break, and is left out.
    public static let longestStep = 0.25
    static let chapterChime = 25
    /// Every scene there is, for a menu or a test.
    public static var allScenes: [SceneID] { SceneCatalog.all.map(\.id) }
    /// The scenes of the crab's day, which only our own island has.
    public static var islandDayScenes: [SceneID] { IslandDay.scenes.map(\.id) }

    public var settings: ShowSettings
    /// While this is true, time doesn't move on.
    public var isPaused = false
    public private(set) var progress: StoryProgress

    /// The scene that's on, if any.
    public private(set) var currentScene: SceneID?
    /// How many sessions have begun, with the one that's on.
    public private(set) var sessionCount = 0
    /// The scenes of this session, in order.
    public var sessionScenes: [SceneID] { plan?.scenes.map(\.id) ?? [] }

    /// How many shells and the like the sea has left on our own island.
    public var thingsOnBeach: Int { beach.count }

    private enum Act {
        case intro(until: Int)
        /// An opening that moves, for files that have one.
        case title(ScenePlayer)
        case scene(ScenePlayer, Scene, began: Int, idleSince: Int?)
        case wait(ScenePlayer, Place.Wait, canStopFrom: Int, began: Int)
        case walk([Pose], shown: Int, since: Int)
        case hold(until: Int)
        case wipe(Wipe, from: Int)
        case black(until: Int)
    }

    /// The light on its way to another part of the day.
    private struct LightChange {
        let pictures: [Canvas]
        let lights: [IslandDay.Light]
        let getsDark: Bool
        let began: Int
    }

    private enum Item {
        case scene(Scene)
        case wait(Place.Wait)
        case walk([Place])
        /// One more look at the last picture.
        case hold
        case wipe(Wipe)
        case black
        /// A session's island, for one that doesn't go on where the last one was.
        case island(Setting, before: Setting?)
    }

    /// How long the picture stays black between sessions.
    private static let blackUpdates = Timebase.updates(seconds: 0.75)
    /// The longest real scene takes about seven minutes.
    private static let longestScene = Timebase.updates(seconds: 15 * 60)
    private static let longestTitle = Timebase.updates(seconds: 60)
    private static let longestStandstill = Timebase.updates(seconds: 90)

    private let files: GameFiles
    private let clock: Clock
    private var dice: Dice
    private var time = Timebase()
    private var unspentMilliseconds = 0.0

    private var stage = Stage()
    private var plan: SessionPlan?
    /// Stands in for `progress` while a chapter is forced, so that scenes still
    /// don't repeat and the real story isn't touched.
    private var forcedProgress = StoryProgress()
    /// For files with a day of their own: which part of it is on, and when each
    /// of its scenes was, counted in scenes.
    private var partOfDay: Int?
    private var lastShown: [SceneID: Int] = [:]
    private var scenesShown = 0
    /// Where the crab is once the session is over. It goes on from there.
    private var lastPlace: Place?
    private var beach: Beach
    private var light = IslandDay.Light()
    private var lightChange: LightChange?
    private var act: Act?
    private var queue: [Item] = []
    private var facing: Facing?
    /// The last thing shown, for the moments when a scene is still loading.
    private var lastStrokes: [Stroke] = []
    private var hasActDrawn = false

    public init(
        files: GameFiles, seed: UInt64 = .random(in: .min ... .max), settings: ShowSettings = ShowSettings(),
        progress: StoryProgress = StoryProgress(), clock: Clock = Clock()
    ) {
        self.files = files
        self.settings = settings
        self.progress = progress
        self.clock = clock
        dice = Dice(seed: seed)
        beach = Beach(seed: ~seed)
        if settings.showsIntro {
            let part = settings.isIntroShort ? 2 : 1
            if let title = player(SceneID(GameFiles.titleScene, part), origin: .zero) {
                act = .title(title)
            } else {
                stage.replaceBackground(with: files.backdrop("INTRO.SCR"))
                act = .intro(until: Timebase.updates(seconds: 3.6))
            }
            if settings.wipes { queue = [.wipe(.circle), .black] }
        }
    }

    // MARK: For the host

    /// Moves the show on by some seconds of real time.
    @discardableResult
    public func advance(by seconds: Double) -> Changes {
        guard !isPaused, seconds > 0 else { return Changes() }
        unspentMilliseconds += min(seconds, Self.longestStep) * 1000
        var changes = Changes()
        while unspentMilliseconds >= Double(Timebase.updateMilliseconds) {
            unspentMilliseconds -= Double(Timebase.updateMilliseconds)
            changes.sounds += step().sounds
            changes.isPictureNew = true
        }
        return changes
    }

    /// Seconds until the next update is due. A host can sleep until then.
    public var timeToNextUpdate: Double {
        max(0, Double(Timebase.updateMilliseconds) - unspentMilliseconds) / 1000
    }

    /// Moves the show on by exactly one update, 55 ms, whatever the time.
    @discardableResult
    public func step() -> Changes {
        var sounds: [Int] = []
        update(sounds: &sounds)
        time.moveOn()
        return Changes(isPictureNew: true, sounds: settings.isSoundOn ? sounds : [])
    }

    public var picture: ShowPicture {
        guard light != IslandDay.Light() else { return ShowPicture(pixels: stage.picture.pixels, palette: files.palette) }
        let palette = files.palette.prefix(16)
        guard !stage.lamps.isEmpty else { return ShowPicture(pixels: stage.picture.pixels, palette: palette.map(light.color)) }
        let count = ShowPicture.lightSteps
        let lit = (0...count).flatMap { step in
            palette.map(light.toward(IslandDay.firelight, share: Double(step) / Double(count)).color)
        }
        return ShowPicture(pixels: stage.picture.pixels, palette: lit, steps: ShowPicture.steps(around: stage.lamps))
    }

    /// Drops what's on and begins a new session with the present settings.
    public func startNewSession() {
        queue = []
        act = nil
        plan = nil
        currentScene = nil
        lightChange = nil
    }

    // MARK: One update

    private func update(sounds: inout [Int]) {
        // An act that turns out to be over makes room for the next at once, so
        // no picture is left without Johnny. Real sessions need two or three
        // rounds. The limit is there for damaged scripts.
        for _ in 0..<16 {
            if act == nil { beginNextAct(sounds: &sounds) }
            if prepareAct() { break }
            endAct()
        }
        moveLight()
        stage.layBackground(time: time)
        // The original draws its decorations over Johnny. The crab spends its
        // day in front of where they stand, so there they come first.
        if files.hasIslandDay { stage.drawDecoration() }
        // What lies on the beach is nearer than the crab, but not nearer than
        // what goes on in the water.
        let beachSheet = files.hasIslandDay ? files.sprites(Beach.sheet) : nil
        var isActInWater = false
        if case .scene(_, let scene, _, _) = act { isActInWater = scene.is(.touchesWater) }
        if let beachSheet, isActInWater { stage.draw(&beach, sheet: beachSheet, now: time.updates) }
        showAct(sounds: &sounds)
        if let beachSheet, !isActInWater { stage.draw(&beach, sheet: beachSheet, now: time.updates) }
        if !files.hasIslandDay { stage.drawDecoration() }
        switch act {
        case .wipe(let wipe, let from): stage.cover(wipe, share: Double(time.updates - from + 1) / Double(wipe.updates + 1))
        case .black: stage.cover(.sideways, share: 1)
        default: break
        }
    }

    private func moveLight() {
        guard let change = lightChange else { return }
        let steps = change.pictures.count - 1
        let along = Double(time.updates - change.began) / Double(IslandDay.lightChange)
        guard along < Double(steps) else {
            stage.replaceBackground(with: change.pictures[steps])
            light = change.lights[steps]
            lightChange = nil
            return
        }
        let step = Int(along)
        light = change.lights[step].toward(change.lights[step + 1], share: along - Double(step))
        // The eye can't follow it faster than this.
        if (time.updates - change.began) % 3 == 0 {
            stage.dissolve(from: change.pictures[step], to: change.pictures[step + 1], share: along - Double(step), getsDark: change.getsDark)
        }
    }

    /// Does what has to happen before drawing. Returns false if the act is over.
    private func prepareAct() -> Bool {
        let now = time.updates
        switch act {
        case nil:
            return false
        case .intro(let until), .hold(let until), .black(let until):
            return now < until
        case .title(var player):
            act = nil // So that the player isn't copied.
            player.applyRules(time: time, dice: &dice)
            let isOver = player.isOver || now > Self.longestTitle
            act = .title(player)
            return !isOver
        case .wipe(let wipe, let from):
            return now < from + wipe.updates
        case .scene(var player, let scene, let began, var idleSince):
            act = nil // So that the player isn't copied.
            player.applyRules(time: time, dice: &dice)
            idleSince = player.isIdle ? idleSince ?? now : nil
            let isStuck = now - began > Self.longestScene || now - (idleSince ?? now) > Self.longestStandstill
            let isOver = player.isOver || isStuck
            act = .scene(player, scene, began: began, idleSince: idleSince)
            return !isOver
        case .wait(var player, let wait, let canStopFrom, let began):
            act = nil
            player.applyRules(time: time, dice: &dice)
            let isEnough = wait.facing != nil && now >= canStopFrom && player.isStandingPlainly
            let isOver = player.isOver || isEnough || now - began > Self.longestScene
            act = .wait(player, wait, canStopFrom: canStopFrom, began: began)
            return !isOver
        case .walk(let poses, let shown, let since):
            guard time.isUp(Walker.ticksPerPose, since: since) else { return !poses.isEmpty }
            act = .walk(poses, shown: shown + 1, since: time.tick)
            return shown + 1 < poses.count
        }
    }

    private func showAct(sounds: inout [Int]) {
        switch act {
        case .scene(var player, let scene, let began, let idleSince):
            act = nil
            player.show(on: &stage, time: time, dice: &dice, sounds: &sounds)
            act = .scene(player, scene, began: began, idleSince: idleSince)
        case .title(var player):
            act = nil
            player.show(on: &stage, time: time, dice: &dice, sounds: &sounds)
            act = .title(player)
        case .wait(var player, let wait, let canStopFrom, let began):
            act = nil
            player.show(on: &stage, time: time, dice: &dice, sounds: &sounds)
            act = .wait(player, wait, canStopFrom: canStopFrom, began: began)
        case .walk(let poses, let shown, _):
            if let sheet = files.sprites(Walker.sheetName) { Walker.draw(poses[shown], sheet: sheet, on: &stage) }
        case .hold, .wipe, .black, .intro, nil:
            break
        }
        if !stage.strokes.isEmpty {
            hasActDrawn = true
            lastStrokes = stage.strokes
        } else if !hasActDrawn {
            for stroke in lastStrokes { stage.draw(stroke) }
        }
    }

    // MARK: From one act to the next

    private func endAct() {
        if case .scene(_, let scene, _, _) = act, let chapter = plan?.chapter, settings.forcedChapter == nil,
           scene.id == Story.chapters[chapter - 1] {
            progress.finishChapter(day: today)
        }
        if case .wait(_, let wait, _, _) = act { facing = wait.facing }
        act = nil
        currentScene = nil
    }

    private func beginNextAct(sounds: inout [Int]) {
        if queue.isEmpty { beginSession() }
        if case .island(let setting, let before) = queue.first {
            queue.removeFirst()
            show(setting, after: before, goesOn: false)
        }
        guard !queue.isEmpty else { return }
        hasActDrawn = false
        let now = time.updates
        switch queue.removeFirst() {
        case .scene(let scene):
            if scene.is(.fullScreen) {
                stage.clear()
                lastStrokes = []
            }
            let origin = scene.origin(islandOffset: stage.scenery?.setting.offset ?? .zero)
            guard let player = player(scene.id, origin: origin) else { return }
            act = .scene(player, scene, began: now, idleSince: nil)
            currentScene = scene.id
            facing = nil
            if let chapter = plan?.chapter, scene.id == Story.chapters[chapter - 1] { sounds.append(Self.chapterChime) }
        case .wait(let wait):
            guard let player = player(wait.id, origin: stage.scenery?.setting.offset ?? .zero) else { return }
            let atLeast = Timebase.updates(seconds: Double(dice.number(in: 30...70)) / 10)
            act = .wait(player, wait, canStopFrom: now + atLeast, began: now)
            currentScene = wait.id
        case .walk(let route):
            let walk = Walker.walk(
                along: route, facing: facing, feet: files.hasIslandDay ? \.crabFeet : \.feet, dice: &dice)
            facing = walk.facing
            act = .walk(walk.poses, shown: 0, since: time.tick)
        case .hold:
            act = .hold(until: now + 1)
        case .wipe(let wipe):
            act = .wipe(wipe, from: now)
        case .black:
            act = .black(until: now + Self.blackUpdates)
        case .island:
            break // Was taken care of above.
        }
    }

    private func player(_ id: SceneID, origin: Point) -> ScenePlayer? {
        files.screenplays[id.fileName].flatMap {
            ScenePlayer(files: files, screenplay: $0, part: id.part, origin: origin)
        }
    }

    // MARK: Sessions

    /// The day of the story, which begins with daylight rather than at midnight.
    private var today: Int {
        let begin = DateComponents(year: 2001, month: 1, day: 1, hour: settings.light.startOfDay)
        let start = clock.calendar.date(from: begin) ?? .distantPast
        return clock.calendar.dateComponents([.day], from: start, to: clock.now()).day ?? 0
    }

    private func beginSession() {
        // Without this it's the first one, or somebody wanted another.
        let isFresh = plan == nil
        let before = isFresh ? nil : stage.scenery?.setting
        sessionCount += 1
        if settings.forcedChapter == nil, settings.forcedScene == nil { progress.begin(day: today) }

        let date = clock.calendar.dateComponents([.month, .day, .hour, .minute], from: clock.now())
        let holiday: Holiday?
        switch settings.decoration {
        case .none: holiday = nil
        case .always(let fixed): holiday = fixed
        case .byCalendar: holiday = Holiday(month: date.month ?? 0, day: date.day ?? 0)
        }
        let minuteOfDay = (date.hour ?? 0) * 60 + (date.minute ?? 0)
        let isNight = settings.light.isNight(minuteOfDay: minuteOfDay)

        let isForced = settings.forcedChapter != nil
        let planner = SessionPlanner(
            settings: settings, progress: isForced ? forcedProgress : progress, isNight: isNight, holiday: holiday)
        let plan: SessionPlan
        if files.hasIslandDay, settings.forcedScene == nil, !isForced {
            let part = IslandDay.part(light: settings.light, minuteOfDay: minuteOfDay)
            plan = planner.plan(
                .init(part: IslandDay.parts[part], isNew: part != partOfDay, lastShown: lastShown, now: before),
                dice: &dice)
            partOfDay = part
            for scene in plan.scenes {
                scenesShown += 1
                lastShown[scene.id] = scenesShown
            }
        } else {
            plan = planner.plan(dice: &dice)
        }
        self.plan = plan
        if settings.forcedScene == nil {
            let shown = plan.scenes.filter { !$0.is(.chapter) }.map(\.id)
            if isForced { forcedProgress.note(shown) } else { progress.note(shown) }
        }

        var setting = plan.setting
        guard files.hasIslandDay else {
            stage.set(Scenery(files: files, setting: setting, dice: &dice))
            lastStrokes = []
            facing = nil
            queue = items(for: plan)
            return
        }
        setting.raftStage = nil // The crab stays.
        // The crab's day goes on by itself if the island is as it was and the
        // crab is where the next scene can find it. A day begins where the last
        // one ended: in its bed.
        let isSameIsland = before.map { $0.offset == setting.offset && $0.tide == setting.tide && $0.holiday == setting.holiday }
        let goesOn = settings.forcedScene == nil && isSameIsland == true && (plan.scenes.first?.start == nil) == (lastPlace == nil)
        queue = items(for: plan, from: goesOn ? lastPlace : nil)
        lastPlace = plan.scenes.last?.end
        if goesOn || isFresh {
            show(setting, after: before, goesOn: goesOn)
            return
        }
        var change: [Item] = [.hold]
        if settings.wipes, let wipe = dice.pick(Wipe.allCases) { change += [.wipe(wipe), .black] }
        queue = change + [.island(setting, before: before)] + queue
    }

    /// Puts up our own island. After another part of the day, its light comes
    /// slowly from the one before.
    private func show(_ setting: Setting, after old: Setting?, goesOn: Bool) {
        let scenery = Scenery(files: files, setting: setting, after: goesOn ? stage.scenery : nil, dice: &dice)
        let goal = IslandDay.light(setting)
        defer { stage.set(scenery) }
        if settings.forcedScene == nil {
            beach.set(setting, keeps: goesOn, sprites: files.sprites(Beach.sheet)?.sprites.count ?? 0, now: time.updates)
        } else {
            beach.clear() // A scene by itself has nothing that isn't part of it.
        }
        if !goesOn {
            lastStrokes = []
            facing = nil
        }
        lightChange = nil
        guard let old, old.isNight != setting.isNight || old.sky != setting.sky,
              settings.forcedScene == nil, let sky = files.backdrop(Scenery.backdropName(old))
        else {
            light = goal
            return
        }
        var pictures = [scenery.background(under: sky)], lights = [IslandDay.light(old)]
        if let between = IslandDay.between(old, setting), let sky = files.backdrop(between.sky) {
            pictures.append(scenery.background(under: sky))
            lights.append(between.light)
        }
        lightChange = LightChange(
            pictures: pictures + [scenery.background()], lights: lights + [goal], getsDark: setting.isNight, began: time.updates)
    }

    private func items(for plan: SessionPlan, from place: Place? = nil) -> [Item] {
        var items: [Item] = []
        // The first scene finds Johnny where it needs him.
        var here = place ?? plan.scenes.first?.start
        for scene in plan.scenes {
            if let place = here, let start = scene.start {
                if settings.forcedScene == nil, dice.oneIn(3), let wait = dice.pick(place.waits) {
                    items.append(.wait(wait))
                }
                if place != start { items.append(.walk(place.route(to: start, dice: &dice))) }
            }
            items.append(.scene(scene))
            here = scene.end
        }
        // The crab's next session may go on from this one, so it's settled then.
        if files.hasIslandDay { return items }
        items.append(.hold)
        if settings.wipes, let wipe = dice.pick(Wipe.allCases) { items += [.wipe(wipe), .black] }
        return items
    }
}
