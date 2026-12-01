# Between Classes

Between Classes is an iPhone planner for high school and college students. It puts class schedules, deadlines, and study time on the same timeline. Students can capture an assignment quickly, break it into steps, and decide what to start between classes.

- **Today** puts the next action, next class, and deadlines within reach.
- **Schedule** shows recurring class meetings and movable work sessions.
- **Assignments** groups schoolwork by course or by deadline and shows progress on individual steps.
- **Courses** organizes each term and lets students choose colors and icons for courses and meetings.

The app uses SwiftUI and on-device SwiftData. It has System, Light, and Dark appearance, an optional focus timer, and a way to recover missed work sessions. These features help students get started and return after an interruption.

## Run on an iPhone simulator

Open `BetweenClasses.xcodeproj` in Xcode 16 or later, select the **BetweenClasses** scheme and an iPhone simulator, then choose **Run**. The app targets iOS 17 and later. For a physical iPhone, choose your signing team for both the app and its Live Activity extension.

Press **⌘U** to run the tests. GitHub Actions builds the app and runs the test suite on an iPhone simulator.

## School connections

**Today → Settings → Connections** lets students choose classes to import from Google Classroom or a participating Jupiter Ed school. Both connections are optional. The default build shows setup requirements until a provider is configured.

Imports bring in classes and assigned work. Repeating an import updates school titles, links, and deadlines where the student has kept the original values. Notes, steps, course colors and icons, and planned work sessions stay in the planner. Imported courses have their own planner entries, and disconnecting keeps imported records on the device. Refresh is manual, and an assignment removed locally may return on a later import.

[Google Classroom setup](docs/school-connections-google-classroom.md) · [Jupiter Ed school gateway contract](docs/jupiter-ed-gateway.md)

## Design preview

![Light appearance design study showing Today and Schedule on the same Wednesday. Both layouts align class times, a planned essay step, and assignment deadlines in a shared time column.](design/today-and-schedule.png)

[Read the product design](docs/product-design.md) · [Static mockup source](design/iphone-planner.html)
