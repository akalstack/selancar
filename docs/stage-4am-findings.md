# Stage 4AM: At a glance

Begun on 2026-12-25. What was tried in the built app is at the end, once there is one.

## How it works
- `CallLink`, `DayGlance` and `GlanceSite` (SelancarCore) are the rules: which link is a call, which event comes next, when something changes, and which sites have a card.
- `CalendarSource` is the small protocol before the calendars of the Mac. `MacCalendars` uses EventKit. Tests and every start without the person's data get `NoCalendars`, so the question of macOS never comes there.
- `Glances` belongs to a profile, `Glance` to a window. The file `glance.json` has only the choice: on or off, which calendars, and that a no was said once.
- GitHub is asked over the connection the person made, with three fixed searches and only tools that read. At most once a minute, and only when the pointer rests on the tile.

## Decided
- **macOS is asked only by the button.** Selancar looks at the permission without asking when it opens the card or comes to the front. After a no the card says so once; Settings, Tabs always says it.
- **Join is only for calls we know,** with an exact address and https. Every other link of an event is left out, also a real one of a small service.
- **An event that begins within ten minutes comes before the one that is going on.**
- **One right after midnight** is shown from ten minutes before it.
- **Declined and canceled events** are left out.
- **What plays comes first,** then the calendar, then GitHub, because a card has one thing.
- **Mentions** are open issues and requests that mention the person, not unread notifications. GitHub's connection has no simple count of those.
- **While a page sees the screen,** events and requests have no names. Selancar cannot know when another app, such as Zoom, shares it.

## Second reader
Somebody who did not build it read it before the first build. What came of it: the card stays while the keyboard is in it; a click right before it comes keeps it away; **Join** takes only the exact form of a room, because a path of Google Meet can send on to another site; runs with made-up data never read the calendars of the Mac; a signed-out GitHub has only its label; mentions are asked for both kinds; private windows have no card at all; and the countdown comes before the mark for unread.

## Sources
- [Accessing the event store](https://developer.apple.com/documentation/eventkit/accessing-the-event-store)
- [TN3153: Adopting API changes for EventKit](https://developer.apple.com/documentation/technotes/tn3153-adopting-api-changes-for-eventkit-in-ios-macos-and-watchos)
- [The right for calendars](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.personal-information.calendars)

## Checks
- `CallLinkTests`, `DayGlanceTests`: hostile links and names, no event, one now, all day, twenty, repeating, midnight, another time zone
- `GlanceTests`: the question, a no, a permission taken away, two profiles, private windows, the file, the card
- `glance.rs`: only GitHub's own server, only tools that read, strange addresses
