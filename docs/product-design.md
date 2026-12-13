# Between Classes product design

Between Classes is an iPhone planner for high school and college students. It brings classes and deadlines together and helps a student decide what to work on next. ADHD-friendly design is part of the shared experience. Students can capture work quickly, turn a large assignment into a small action, and pick up a plan after an interruption.

The app uses SwiftUI and on-device SwiftData so students can read and update their planner offline.

## Daybook

The four tabs share paper and forest colors with thin rules between rows. The original type setting pairs EB Garamond headings with system body text. Other typefaces remain available. The Daybreak app icon combines a rising sun and an open book. The campus illustration changes to moonlight in dark mode. The illustration setting also applies to Focus setup and share cards.

Today leads with the next class and its location. It keeps the next action beside its assignment and shows up to two other open assignments, with a count of additional work due today or overdue. **View all** opens the full assignment list. The weekly total links to the recap and private history.

Schedule places class meetings, deadlines and planned sessions in a shared time column. Within the day view, a suggestion can appear in an open interval before a class. A timed deadline or pending study block can shorten that interval. A date-only deadline leaves the day available. The suggested timer uses 5, 10 or 15 minutes, reserving five minutes for the walk. For example, a 34-minute gap offers 15 minutes of focus. A gap under ten minutes leaves the decision to the student.

Focus uses Studio’s single-step layout with a task switcher, a timer and the next class. A student can minimize a running or paused session and return to it from any tab.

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

The app offers **System**, **Light**, and **Dark** appearance, with System as the default. Course colors adapt to each appearance. Text and icons identify courses and status alongside color. A small set of quick choices appears on the course page. **All** opens the full picker, including personal swatches and the color wheel.

## Focus and unfinished work

A step can open an optional focus timer. Students return to the same step to keep working, mark it done, or plan another time.

- **Personal priority.** Flag multiple assignments as high priority and filter them in Assignments. Pinning chooses the work featured on Today. Choosing a different task temporarily leaves the pin and priority flags intact.
- **Missed study sessions.** A student can start or move an earlier plan. The original deadline stays visible.
- **Lock Screen timer.** The optional Live Activity shows a generic title and the remaining time. Tapping it opens the active session. Assignment titles stay private.
- **Progress.** A study day counts when the student logs focus time or finishes an assignment, step or work session. Only logged focus time counts toward the weekly time goal. A share card shows duration and date by default. The student can hide the date or add a course name. Assignment and step titles and restart notes stay off the card.

## Design references

- The Homework, Organization, and Planning Skills program gives students practice recording assignments, breaking them into manageable pieces, and deciding when to work on them. Between Classes takes inspiration from those activities. [HOPS study](https://pmc.ncbi.nlm.nih.gov/articles/PMC4209597/)
- Studies of fixed and self-chosen work breaks support offering students a choice of session length and a way to pause or continue. [Study on Pomodoro and self-regulated breaks](https://pubmed.ncbi.nlm.nih.gov/40723645/)
- The shared time column and restrained page layout draw from print grid and typography principles. Course symbols and labeled deadlines preserve meaning in both appearances. [Grid System 101](https://www.explorersdesign.com/grid-system-101-a-beginners-glossary/) · [Principles of Universal Design](https://design.ncsu.edu/research/center-for-universal-design/)
- The visual study combined [Tilda’s editorial and Swiss styles](https://tilda.education/en/web-design-styles), [UI Style Guide’s paper examples](https://www.uistyleguide.com/style/e-ink-paper), [DesignerUp’s Bauhaus shapes](https://designerup.co/blog/here-are-6-5-of-the-most-popular-ui-design-trends-and-how-to-design-them/) and [Muzli’s mobile layouts](https://muz.li/inspiration/mobile-app-design-inspiration/).
