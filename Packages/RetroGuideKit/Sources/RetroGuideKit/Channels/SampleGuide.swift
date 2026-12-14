import Foundation

/// Standalone schedules for exploring the guide before connecting a library.
/// These channels have no playback sources and never enter the saved lineup.
public enum SampleGuide {
    private static let namespace = "guide-preview"
    private static let firstNumber = 101

    public static func channels(movies: String, shows: String) -> [Channel] {
        let examples: [(String, Audience, [String])] = [
            (movies, .teen, ["Night Train", "Cold Trail", "Signal Hill", "Seventh Sky"]),
            (shows, .family, ["Orbit Lab", "Sea Glass", "By Rail", "Peak Season"]),
            (Audience.kids.displayName, .kids, ["Kite Crew", "Pip & Pebble", "Tiny Titans", "Moon Bugs"]),
            (Audience.family.displayName, .family, ["Camp Maple", "Wild Isles", "Cloud Nine", "Field Trip"])
        ]
        return examples.enumerated().map { offset, example in
            let (name, audience, titles) = example
            let number = firstNumber + offset
            let id = "\(namespace)-\(number)"
            let definition = ChannelDefinition(id: id, number: number, name: name, rule: ChannelRule(),
                                               ordering: .releaseOrder, source: .curated)
            let items = titles.enumerated().map { index, title in
                MediaItem(serverID: namespace, itemKey: "\(id)-\(index)", libraryID: id, kind: .movie,
                          title: title, duration: ScheduleGrid.halfHour.interval, audience: audience)
            }
            return Channel(definition: definition, items: items, isHidden: false, grid: .halfHour)
        }
    }
}
