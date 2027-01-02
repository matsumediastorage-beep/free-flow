import Foundation

@testable import FlowKit

/// Made-up dictations and settings for the pictures and their tests. Everything
/// here is invented and fixed, so a picture comes out the same on any Mac, on
/// any day.
enum SampleData {

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static let locale = Locale(identifier: "en_US@hours=h23")

    /// Monday, January 4, 2027, 14:44 UTC.
    static let now = date(month: 1, day: 4, hour: 14, minute: 44)

    static let words = ["Supabase", "Aoi Studio", "Kenji", "Shimokitazawa", "OKR", "Figma"]

    /// The app's first-run settings, with this cleanup engine. Nothing is
    /// saved, because it all goes through the registration domain; setting a
    /// property would write a preference file. That domain is shared by every
    /// `UserDefaults` in the process, so everything the Settings screen shows is
    /// registered here, and a picture never shows what something else left there.
    @MainActor
    static func settings(_ engine: CleanupEngine) -> Settings {
        let defaults = UserDefaults(suiteName: "FlowTests.\(UUID())")!
        defaults.register(defaults: [
            "hotkey": Hotkey.leftShift.rawValue,
            "holdThreshold": 0.3,
            "cleanupEngine": engine.rawValue,
            "cleanupStyle": CleanupStyle.polished.rawValue,
            "useScreenContext": true,
            "retentionDays": 0,
            "playSounds": true,
            "showInDock": true,
        ])
        let settings = Settings(defaults: defaults)
        precondition(settings.cleanupEngine == engine, "has the setting's key changed?")
        return settings
    }

    /// A cleanup that worked, two minutes before `now`.
    static let cleanupStatus = CleanupStatus(
        at: now.addingTimeInterval(-120), succeeded: true, detail: "Cleaned on-device",
        seconds: 0.64)

    static func sidebar(missing: [Permission] = []) -> SidebarState {
        SidebarState(readiness: .ready, hotkeyName: "Left Shift", missing: missing, version: "0.4.0")
    }

    /// Nine dictations, newest first: four today, two yesterday, three older,
    /// the last of them more than a week back.
    static func entries() -> [DictationEntry] {
        [
            entry(
                1, date(month: 1, day: 4, hour: 14, minute: 42), in: "Slack", seconds: 14,
                "Kenji, the new booking page is ready for you to look at. I moved the Supabase keys out of the client, so please pull before you run it. If the calendar still loads slowly, send me a screen recording and I'll dig in after lunch.",
                raw: "Kenji, the new booking page is ready for you to look at. I moved the super base keys out of the client, so please pull before you run it. If the calendar still loads slowly, send me a screen recording and I'll dig in after lunch."
            ),
            entry(
                2, date(month: 1, day: 4, hour: 13, minute: 5), in: "Mail", seconds: 27,
                "Hi Mia, thanks for sending the floor plan. The corner room works best for us because it gets the morning light and there is space for the long table. Could you hold it for the twentieth and the twenty-first, and let me know by Wednesday whether the loading door opens before eight? We will have two carts and about six cases. Happy to pay the deposit as soon as the dates are confirmed."
            ),
            entry(
                3, date(month: 1, day: 4, hour: 10, minute: 42), in: "Notes", seconds: 58,
                "Notes from the planning call. We agreed on three OKR lines for the quarter. First, cut the time it takes a new customer to make their first booking from nine minutes to four. Second, answer every support message the same working day. Third, ship the Japanese version of the site before the end of March. Ren owns the first one and will share a draft plan on Thursday. Hana is going to count how many messages we get on a normal day so we know whether the second goal is realistic. The third depends on the translation, which is about two thirds done. We decided not to add a fourth goal, even though the mobile app came up twice, because nobody has time to own it until spring. Next call is on the eighteenth, and everybody brings one number, not a slide deck."
            ),
            entry(
                4, date(month: 1, day: 4, hour: 9, minute: 15), in: "Figma", seconds: 31,
                "The spacing on this screen feels right now, but the two buttons still compete with each other. Can we make the first one filled and leave the second as plain text? I would also drop the icon next to the heading, since it says the same thing as the word. On the small size the price wraps onto a second line, so either shorten the label or let the price sit underneath it on purpose. Everything else is good to go."
            ),
            entry(
                5, date(month: 1, day: 3, hour: 17, minute: 30), in: "Mail", seconds: 72,
                "Hello everyone, here is where the Shimokitazawa pop-up stands. The space is booked from Friday to Sunday and we can get in from noon on Thursday to set up. Aoi Studio is printing the window sign and the small cards, and both should arrive on Wednesday afternoon. I still need two people for the Saturday evening shift, so please reply if you can take it. We will bring the card reader, the long extension lead and the folding shelves from the office. Please do not bring extra boxes, because there is nowhere to keep them out of sight. The neighbours have asked us to keep the music low after seven, which seems fair. If it rains, the queue goes along the inside wall instead of the street, and Ren has already marked the floor for that. I will send a one-page sheet with the door code, the schedule and everybody's phone number on Wednesday night. Thank you all for the work you have put in so far, it is going to look great.",
                pinned: true
            ),
            entry(
                6, date(month: 1, day: 3, hour: 11, minute: 8), in: "Slack", seconds: 49,
                "I went through the slow queries this morning and found the main problem. The bookings list asks for every guest one at a time, so a busy weekend turns into about three hundred small requests. I changed it to ask once for the whole page and the load time dropped from four seconds to under one. I have not touched the export yet, because it uses the same code in a slightly different way and I want a test around it first. Can somebody check the numbers on the staging site before I merge? Look at a month with a lot of bookings, and try it once with the filter on and once with it off. If both look right I will put it live tomorrow morning and watch it for an hour."
            ),
            entry(
                7, date(month: 12, day: 31, hour: 16, minute: 20), in: "Pages", seconds: 96,
                longText
            ),
            entry(
                8, date(month: 12, day: 29, hour: 8, minute: 50), in: "Messages", seconds: 54,
                "Good morning, quick summary before I get on the train. The video is cut and the sound is clean, but I am not happy with the first ten seconds. It opens on the logo, and by the time anything happens people will have scrolled past. I would rather start on the hands folding the paper and bring the name in at the end. That means we lose the slow pan across the street, which I know you like, so let me try both and send you two versions tonight. The captions are done in English and Japanese. Could you read the Japanese one more time, especially the line about opening hours? It sounded a little stiff to me. I also need the final price list before we can lock the last card, so if that is going to change, please tell me today and not on Friday. I am free to talk any time after two."
            ),
            // No app name: the one it went into could not be read.
            entry(
                9, date(month: 12, day: 22, hour: 15, minute: 12), in: nil, seconds: 9,
                "Remember to order more of the thick card stock, and ask whether the grey comes in a warmer shade."
            ),
        ]
    }

    /// About 1,400 characters, for anything that has to cope with a lot of text.
    static let longText =
        "Here is my first pass at the introduction for the handbook. Most of the questions new people ask in their first month have the same few answers, and right now those answers live in six different places. This handbook puts them in one. It is not a rule book, and it will not cover every case. When it does not help, ask the person nearest to you, and then add what you learned so the next person finds it here. The first part explains how a normal week runs: what happens on Monday, when we review each other's work, and why Friday afternoons are kept free of meetings. The second part is about tools. It says which one we use for what, who can give you access, and what to do when something breaks outside office hours. The third part covers the customers, with a short page on each group, what they care about, and the mistakes we have made with them before. Please read the third part first, even though it comes last, because everything else makes more sense once you know who the work is for. We plan to go through the whole thing twice a year and take out whatever is no longer true. A short handbook that is right beats a long one that is nearly right. If a page has not been changed in a year, treat it with some suspicion and check with somebody before you rely on it. Comments are welcome on every line, including this one, and nothing here is final until the whole team has read it."

    // MARK: - Building

    private static func entry(
        _ number: Int, _ createdAt: Date, in appName: String?, seconds: TimeInterval,
        _ text: String, raw: String? = nil, pinned: Bool = false
    ) -> DictationEntry {
        DictationEntry(
            id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(number)")!,
            createdAt: createdAt, rawText: raw ?? text, finalText: text,
            audioDuration: seconds, appName: appName, isPinned: pinned)
    }

    /// The winter the samples are set in: December is 2026, January is 2027.
    private static func date(month: Int, day: Int, hour: Int, minute: Int) -> Date {
        calendar.date(
            from: DateComponents(
                year: month == 12 ? 2026 : 2027, month: month, day: day, hour: hour,
                minute: minute))!
    }
}
