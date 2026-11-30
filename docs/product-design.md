# Between Classes product design

Between Classes is a design for an iPhone planner for high school and college students. It brings classes and deadlines together and helps a student decide what to work on next. ADHD-friendly design is part of the shared experience. Students can capture work quickly, turn a large assignment into a small action, and pick up a plan after an interruption.

The first version is scoped to iPhone. The proposed technical direction is SwiftUI with on-device SwiftData persistence so students can read and update their planner offline.

## Navigation

| Tab | What students can do |
| --- | --- |
| **Today** | See the next class, work due today, and one assignment step they can start. Use Quick Add to capture a task with a title and fill in the course or deadline later. |
| **Schedule** | Browse the week and read each day as an agenda of classes, exams, deadlines, and planned study sessions. Open any item to see its details. |
| **Assignments** | Browse work by course or due date. Open an assignment to see its deadline, notes or source link, and optional checklist of steps. |
| **Courses** | Set up term courses, recurring class meetings, and course appearance. Open the schedule or assignments for a specific course. |

The screens refer to the same records. Tapping a planned study session in Schedule opens the same step that appears in Today and on its assignment. Returning to the previous screen restores the week or filtered list the student was viewing.

## Classes, deadlines, and work plans

A term contains courses. A course has class meetings and assignments. Each assignment can have a single level of optional steps. A recurring meeting series can cover a lecture, lab, or discussion. Weekly and alternating schedules support both a high school rotation and separate college lecture and lab times. A single occurrence can be moved or cancelled when needed.

An assignment has its own deadline. A step can have an estimated duration and a separate planned start. For example, an essay can be due Friday at 11:59 PM while its outline is planned for Wednesday at 3:30 PM. Moving the outline leaves the essay deadline intact. When the student knows only the due day, the app shows that day. Assignments without dates remain accessible in the assignment list.

Use text labels such as **Due today** and **Overdue** to make deadline urgency visible. Completing a step updates the checklist. The student marks the assignment done when they finish or submit it.

## Course identity and appearance

Courses have an editable color and an optional icon, visible alongside the course name. Students can pick different icons and colors for sections of the same subject. The icon picker supports searching by name or subject. Meetings inherit the course icon by default, and a recurring meeting series can use its own icon while keeping the course color. A chemistry lecture and lab can therefore share a color and use different symbols.

The app offers **System**, **Light**, and **Dark** appearance, with System as the default. Course colors adapt to each appearance. Text and icons identify courses and status alongside color. The visual direction uses system typography, flat rows, and clear spacing, with aligned times across the Today and Schedule agendas.

## Focus and unfinished work

A step can open an optional focus timer. Students return to the same step to keep working, mark it done, or plan another time.

- **Today’s deadlines.** The proposed default shows up to three assignments in deadline order, with **See all** when more are due.
- **Missed study sessions.** The proposed recovery card offers **Start now** and **Move**. The original assignment deadline stays visible.
- **Lock Screen timer.** The proposed Live Activity displays **Focus session** and the remaining time. Tapping it opens the active session. The Lock Screen uses the system appearance and keeps assignment titles private.
- **Personal priority.** The proposed **Pin to Today** action lets students surface work that matters to them while keeping the list of actual deadlines visible.
- **Progress.** The checklist records useful work. An optional weekly goal could let students pick a target, such as starting work on three days that suit their schedule.
- **iPhone integrations.** Possible additions include saving assignment links from the Share Sheet and exporting classes or work sessions to Apple Calendar.

## Design references

- The Homework, Organization, and Planning Skills program gives students practice recording assignments, breaking them into manageable pieces, and deciding when to work on them. Between Classes takes inspiration from those activities. [HOPS study](https://pmc.ncbi.nlm.nih.gov/articles/PMC4209597/)
- Studies of fixed and self-chosen work breaks support offering students a choice of session length and a way to pause or continue. [Study on Pomodoro and self-regulated breaks](https://pubmed.ncbi.nlm.nih.gov/40723645/)
- The shared time column and restrained page layout draw from print grid and typography principles. Course symbols and labeled deadlines preserve meaning in both appearances. [Grid System 101](https://www.explorersdesign.com/grid-system-101-a-beginners-glossary/) · [Principles of Universal Design](https://design.ncsu.edu/research/center-for-universal-design/)
