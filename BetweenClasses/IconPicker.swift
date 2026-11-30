import SwiftUI
import UIKit

struct CourseMark: View {
    let tintKey: String
    let icon: String
    var size: CGFloat = 18

    var body: some View {
        Group {
            if !icon.isEmpty, UIImage(systemName: icon) != nil {
                Image(systemName: icon)
                    .font(.system(size: size, weight: .medium))
            } else {
                Circle()
                    .frame(width: size * 0.44, height: size * 0.44)
            }
        }
        .foregroundStyle(PlannerStyle.tint(tintKey))
        .frame(width: size + 4, height: size + 4)
        .accessibilityHidden(true)
    }
}

struct CourseAppearanceFields: View {
    @Binding var tintKey: String
    @Binding var icon: String
    @State private var isChoosingIcon = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Course color")
                .font(.headline)
                .foregroundStyle(PlannerStyle.ink)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 8) {
                ForEach(PlannerStyle.courseColors) { color in
                    let isSelected = tintKey == color.id
                    Button {
                        tintKey = color.id
                    } label: {
                        VStack(spacing: 5) {
                            Circle()
                                .fill(color.tint)
                                .frame(width: 24, height: 24)
                                .overlay {
                                    if isSelected {
                                        Circle()
                                            .strokeBorder(PlannerStyle.ink, lineWidth: 2)
                                            .padding(-4)
                                    }
                                }
                                .accessibilityHidden(true)
                            Text(color.name)
                                .font(.caption)
                                .foregroundStyle(PlannerStyle.ink)
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            Divider()

            Button {
                isChoosingIcon = true
            } label: {
                HStack(spacing: 8) {
                    Text("Course icon")
                        .foregroundStyle(PlannerStyle.ink)
                    Spacer()
                    if !icon.isEmpty {
                        CourseMark(tintKey: tintKey, icon: icon)
                    }
                    Text(CourseIconLibrary.title(for: icon))
                        .foregroundStyle(PlannerStyle.muted)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(PlannerStyle.muted)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 6)
        .sheet(isPresented: $isChoosingIcon) {
            NavigationStack {
                IconPicker(selection: $icon)
            }
        }
    }
}

struct IconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    var allowsNone = true
    @State private var search = ""

    private var groups: [CourseIconLibrary.Category] {
        let terms = search.split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return CourseIconLibrary.available }

        return CourseIconLibrary.available.compactMap { category in
            let matches = category.entries.filter { entry in
                let text = "\(entry.title) \(entry.keywords) \(category.title)"
                return terms.allSatisfy { text.localizedStandardContains(String($0)) }
            }
            return matches.isEmpty ? nil : .init(title: category.title, entries: matches)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                let visibleGroups = groups
                if allowsNone, search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        choose("")
                    } label: {
                        Label("No icon", systemImage: selection.isEmpty ? "checkmark.circle.fill" : "nosign")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .foregroundStyle(PlannerStyle.accent)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection.isEmpty ? .isSelected : [])
                }

                if visibleGroups.isEmpty {
                    ContentUnavailableView.search(text: search)
                }

                ForEach(visibleGroups) { category in
                    VStack(alignment: .leading, spacing: 9) {
                        Text(category.title)
                            .font(.headline)
                            .foregroundStyle(PlannerStyle.ink)
                            .accessibilityAddTraits(.isHeader)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 81), spacing: 8)], spacing: 8) {
                            ForEach(category.entries) { entry in
                                tile(entry)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(PlannerStyle.background.ignoresSafeArea())
        .navigationTitle("Choose icon")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Icon or subject")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
        }
    }

    private func tile(_ entry: CourseIconLibrary.Entry) -> some View {
        let isSelected = selection == entry.id
        return Button {
            choose(entry.id)
        } label: {
            VStack(spacing: 7) {
                Image(systemName: entry.id)
                    .font(.title3)
                    .accessibilityHidden(true)
                Text(entry.title)
                    .font(.caption)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 60)
            .foregroundStyle(isSelected ? PlannerStyle.accent : PlannerStyle.ink)
            .background(PlannerStyle.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(PlannerStyle.accent)
                        .padding(4)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func choose(_ icon: String) {
        selection = icon
        dismiss()
    }
}

@MainActor
private enum CourseIconLibrary {
    struct Entry: Identifiable {
        let id: String
        let title: String
        let keywords: String

        init(_ id: String, _ title: String, _ keywords: String = "") {
            self.id = id
            self.title = title
            self.keywords = keywords
        }
    }

    struct Category: Identifiable {
        let title: String
        let entries: [Entry]

        var id: String { title }
    }

    static func title(for icon: String) -> String {
        if icon.isEmpty { return "None" }
        return available.lazy.flatMap(\.entries).first { $0.id == icon }?.title ?? "Custom icon"
    }

    static let available = categories.map { category in
        Category(title: category.title, entries: category.entries.filter { UIImage(systemName: $0.id) != nil })
    }

    private static let categories: [Category] = [
        .init(title: "School", entries: [
            .init("book", "Book", "reading english literature seminar"),
            .init("books.vertical", "Books", "library literature reading"),
            .init("bookmark", "Bookmark", "reading saved page"),
            .init("pencil", "Pencil", "writing drawing"),
            .init("highlighter", "Highlighter", "review writing studying"),
            .init("eraser", "Eraser", "drawing edit"),
            .init("graduationcap", "Graduation cap", "school college academic"),
            .init("studentdesk", "Desk", "lecture classroom"),
            .init("backpack", "Backpack", "school bag"),
            .init("note.text", "Notes", "class writing"),
            .init("doc.text", "Document", "paper assignment essay"),
            .init("list.clipboard", "Clipboard", "checklist test homework"),
            .init("calendar", "Calendar", "schedule class date"),
            .init("clock", "Clock", "time schedule"),
            .init("bubble.left.and.bubble.right", "Discussion", "language seminar conversation chat"),
            .init("person.2", "Group", "discussion team people"),
        ]),
        .init(title: "Math and science", entries: [
            .init("ruler", "Ruler", "geometry length measure"),
            .init("function", "Function", "algebra calculus equation"),
            .init("sum", "Sum", "statistics algebra equation"),
            .init("chart.bar", "Bar chart", "statistics data economics"),
            .init("chart.line.uptrend.xyaxis", "Line chart", "statistics graph finance"),
            .init("atom", "Atom", "physics chemistry molecule"),
            .init("flask", "Flask", "chemistry lab experiment"),
            .init("testtube.2", "Test tubes", "chemistry lab biology experiment"),
            .init("microscope", "Microscope", "biology lab experiment"),
            .init("thermometer", "Thermometer", "temperature physics climate"),
            .init("waveform.path.ecg", "Pulse", "medicine health biology"),
            .init("cross.case", "Medical kit", "medicine health nursing"),
            .init("brain.head.profile", "Brain", "psychology health biology"),
            .init("bolt", "Lightning", "electricity engineering physics"),
            .init("eye", "Eye", "anatomy health vision"),
        ]),
        .init(title: "Nature and geography", entries: [
            .init("leaf", "Leaf", "botany biology ecology"),
            .init("tree", "Tree", "environment biology ecology"),
            .init("globe", "Globe", "world geography international languages"),
            .init("moon.stars", "Moon", "space astronomy"),
            .init("sun.max", "Sun", "space astronomy weather"),
            .init("cloud.sun", "Weather", "climate geography"),
            .init("drop", "Water", "chemistry weather ocean"),
            .init("pawprint", "Paw", "animals biology veterinary"),
            .init("ant", "Ant", "insect biology zoology"),
            .init("tortoise", "Turtle", "reptile biology zoology"),
            .init("fish", "Fish", "ocean biology science"),
            .init("bird", "Bird", "biology wildlife science"),
            .init("map", "Map", "geography history social studies"),
            .init("location", "Location", "geography navigation"),
            .init("mountain.2", "Mountains", "geology geography hiking"),
        ]),
        .init(title: "Technology", entries: [
            .init("laptopcomputer", "Laptop", "computer coding programming information"),
            .init("desktopcomputer", "Desktop", "computer lab screen"),
            .init("terminal", "Terminal", "computer coding programming software"),
            .init("cpu", "Processor", "computer electronics hardware engineering"),
            .init("network", "Network", "computer internet technology"),
            .init("wifi", "Wi-Fi", "computer internet wireless"),
            .init("gearshape", "Gear", "engineering mechanics technology"),
            .init("hammer", "Hammer", "shop construction engineering"),
            .init("wrench.and.screwdriver", "Tools", "engineering workshop mechanics"),
            .init("lightbulb", "Light bulb", "idea invention design"),
            .init("camera", "Camera", "photography digital media"),
            .init("video", "Video", "cinema filmmaking media"),
            .init("headphones", "Headphones", "audio listening music"),
            .init("mic", "Microphone", "recording audio speech"),
            .init("printer", "Printer", "publishing technology"),
        ]),
        .init(title: "Arts and humanities", entries: [
            .init("paintpalette", "Palette", "fine arts painting drawing studio"),
            .init("paintbrush", "Paintbrush", "art painting studio"),
            .init("photo.artframe", "Picture frame", "art photography gallery"),
            .init("music.note", "Music note", "choir band music theory"),
            .init("guitars", "Guitar", "band music instrument"),
            .init("pianokeys", "Piano", "keyboard music instrument"),
            .init("metronome", "Metronome", "music rhythm tempo"),
            .init("theatermasks", "Theater", "drama performance acting"),
            .init("film", "Film", "cinema media arts"),
            .init("scissors", "Scissors", "craft art design sewing"),
            .init("building.columns", "Columns", "history government classical civics"),
            .init("scalemass", "Scale", "law civics mock trial government justice measurement"),
            .init("scroll", "Scroll", "history writing classics"),
            .init("quote.bubble", "Quotation", "languages english writing"),
        ]),
        .init(title: "Sports and activities", entries: [
            .init("sportscourt", "Court", "sports physical education fitness"),
            .init("basketball", "Basketball", "sports student club physical education"),
            .init("soccerball", "Soccer", "sports football physical education"),
            .init("tennis.racket", "Tennis", "sports racquet physical education"),
            .init("bicycle", "Bicycle", "cycling sports transportation"),
            .init("figure.run", "Running", "track sports exercise physical education"),
            .init("trophy", "Trophy", "team win award competition"),
            .init("fork.knife", "Meal", "lunch cooking food culinary"),
            .init("cup.and.saucer", "Break", "coffee tea break"),
            .init("flag", "Flag", "milestone goal activity club"),
            .init("sailboat", "Sailboat", "water sports travel"),
            .init("bus", "Bus", "commute transportation school"),
            .init("airplane", "Airplane", "travel aviation aerospace"),
            .init("sparkles", "Sparkles", "new idea creative project"),
            .init("star", "Star", "favorite goal activity"),
        ]),
    ]
}
