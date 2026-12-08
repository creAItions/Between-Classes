# Between Classes

Between Classes is an iPhone planner for high school and college students. It puts class schedules, deadlines, and study time on the same timeline. Students can capture an assignment quickly, break it into steps, and decide what to start between classes.

- **Today** puts the next action, next class, and deadlines within reach.
- **Schedule** shows recurring class meetings and movable work sessions.
- **Assignments** groups schoolwork by course or by deadline and shows progress on individual steps.
- **Courses** organizes each term and lets students choose colors and icons for courses and meetings.

The app uses SwiftUI and on-device SwiftData. It has System, Light, and Dark appearance, an optional focus timer, and a way to recover missed work sessions. These features help students get started and return after an interruption.

## Focus history

Save a focus session to keep a private record of the time you logged. Pauses and breaks are excluded. You can log time while keeping the assignment step open, and add a note for the next time you work on the assignment.

**Today → This week** shows focus time, study days, and a course breakdown. Open **Focus history** to revisit individual sessions or share a card through the iPhone Share Sheet. A card preview lets you choose whether to include the course name.

## Customize the planner

Open **Today → Settings → Appearance → Typeface** to preview and choose a planner typeface. The list includes system styles, Atkinson Hyperlegible Next, Spectral, and classic serif and sans-serif options. Display faces such as Didot and Playfair Display are used for headings. [Font credits and licenses](docs/font-licenses.md)

Open a course and choose **Edit → Course color** to pick one of 18 presets or save a custom color with the color wheel. Saved colors are available across courses on the device. The planner adapts course markers to Light, Dark, and increased contrast while keeping the original custom color available in the picker.

## Run on an iPhone simulator

Open `BetweenClasses.xcodeproj` in Xcode 16 or later, select the **BetweenClasses** scheme and an iPhone simulator, then choose **Run**. The app targets iOS 17 and later. For a physical iPhone, choose your signing team for both the app and its Live Activity extension.

Press **⌘U** to run the calendar, deadline, and focus timer tests. GitHub Actions builds the app and runs the test suite on an iPhone simulator.

## Design preview

![Light appearance design study showing Today and Schedule on the same Wednesday. Both layouts align class times, a planned essay step, and assignment deadlines in a shared time column.](design/today-and-schedule.png)

[Read the product design](docs/product-design.md) · [Static mockup source](design/iphone-planner.html)
