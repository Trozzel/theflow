# Calendars and Forecast

[TheFlow README](../../README.md)

**Forecast** is a scrollable agenda. Overdue work appears first. Upcoming due dates, deferred dates, and calendar events are grouped by day, so you can see what needs to get done alongside the time you have committed.

![TheFlow Forecast with overdue and upcoming tasks, a timed garden planning call, and an all-day seed swap](../images/mac-forecast.png)

*Forecast with fictional tasks and calendar events.*

## Connect calendars on Mac

1. Open **Settings** with **⌘,** and scroll to **Calendars**.
2. Click **Connect Calendar** and grant macOS Calendar access when prompted. TheFlow uses this permission to read existing events. [Apple’s Calendar access documentation](https://developer.apple.com/documentation/EventKit/accessing-the-event-store)
3. Check the calendars you want in Forecast and click **Save**. The list comes from the calendars available in macOS Calendar. Calendar selections are saved on this Mac.
4. Open **Forecast**. Each day shows its dated tasks and a **Calendar events** section when it has events. The rows show the calendar name and either the event time or **All day**.

Scroll forward to see later dates. If the agenda has too few items to scroll, use **Load later dates** to extend the calendar range.

To hide a calendar, uncheck it in **Settings → Calendars** and save. TheFlow reads calendar events for display and keeps task changes in its own database.

See [Deferred dates and due dates](../dates/README.md) for deciding which dates to put on tasks.
