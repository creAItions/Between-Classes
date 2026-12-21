# Between Classes

Between Classes is an iPhone planner for high school and college students. It puts class schedules, deadlines, and study time on the same timeline. Students can capture an assignment quickly, break it into steps, and decide what to start between classes.

- **Today** shows the next class, a step to start, and a short list of deadlines. Open the step menu to switch tasks or plan a time.
- **Schedule** puts classes, work sessions and deadlines on a timeline. A free interval before class can offer a short focus session.
- **Assignments** filters open, high-priority and submitted work by course or deadline. Marking a step done leaves the assignment open.
- **Courses** organizes each term and lets students choose colors and icons for courses and meetings.

The app uses SwiftUI and on-device SwiftData. It has System, Light, and Dark appearance, an optional focus timer, and a way to recover missed work sessions. These features help students get started and return after an interruption.

## Import a class schedule

Open **Courses → + → Import schedule** or use **Import schedule** on an empty Today screen. Scan a paper schedule on an iPhone, choose a photo or screenshot, or open a PDF. Camera scans and PDFs can contain up to eight pages. The app uses VisionKit, Vision and PDFKit on the device. The source pages and recognized lines stay in memory during review. Only confirmed planner records are saved.

Start with a printed English list or table with one class per row, including a name, meeting days and a time range. Try the [example PDF](BetweenClassesTests/ExampleSchedule.pdf). It has three courses and nine weekly meetings, including a Wednesday lab.

1. Compare the draft with **Original**. Check the dates and choose a term if you have one. Dates default to today with no end unless the source has a clear labeled term range.
2. Tap a meeting to check its original text, change its details and confirm. Deselect rows you want to skip and add any missing meetings.
3. Tap **Add to my schedule**. The preview flags overlaps and skips duplicate weekly meetings for the same course and section in the chosen term.

This first version imports weekly meetings. Rotating days, calendar grids, handwriting and period-only schedules without clock times may need manual entry. Keep using the course editor for alternating weeks or exceptions.

## Focus

Tap **Focus** on Today to start a short session. Open an assignment to choose 15 minutes, 25 minutes, untimed work or a custom timer. **Minimize** keeps the active timer above the tabs. **Switch** lets you pick a different step without changing what’s pinned. If a timer is running, you can review the current session before switching.

### Focus history

Save a focus session to keep a private record of the time you logged. Pauses and breaks are excluded. You can log time while keeping the assignment step open, and add a note for the next time you work on the assignment.

**Today → This week** shows focus time, study days, and a course breakdown. Open **Focus history** to revisit individual sessions or share a card through the iPhone Share Sheet. A card preview lets you choose whether to include the course name.

## Customize the planner

Tap the moon or sun for a quick appearance change. Use the gear on Today to restore **System** appearance or turn off planner illustrations.

Open **Today → Settings → Appearance → Typeface** to preview and choose a planner typeface. The list includes system styles, Atkinson Hyperlegible Next, Spectral, and classic serif and sans-serif options. Display faces such as Didot and Playfair Display are used for headings. [Font credits and licenses](docs/font-licenses.md)

Open a course to set its color or icon directly. Tap **All** to browse the full icon library, pick one of 18 colors or save a custom color with the color wheel. Saved colors are available across courses on the device. The planner adapts course markers to Light, Dark, and increased contrast while keeping the original custom color available in the picker.

## Run on an iPhone simulator

Open `BetweenClasses.xcodeproj` in Xcode 16 or later, select the **BetweenClasses** scheme and an iPhone simulator, then choose **Run**. The app targets iOS 17 and later. For a physical iPhone, choose your signing team for both the app and its Live Activity extension.

Press **⌘U** to run the calendar, deadline, and focus timer tests. GitHub Actions builds the app and runs the test suite on an iPhone simulator.

## Design

[Daybook and the iPhone planner](docs/product-design.md) · [Daybreak icon source](design/Daybreak.svg) · [Dark icon source](design/DaybreakDark.svg)

The original [static study](design/iphone-planner.html) documents the earlier layout. The iPhone simulator test suite renders the current tabs, Focus setup and paused timer with synthetic data in an isolated store. The screenshots are available as test attachments in Xcode.
