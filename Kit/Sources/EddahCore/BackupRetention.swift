import Foundation

/// Which backups to keep: the newest ten, and the newest one of every month.
public enum BackupRetention {
  public static func expired(_ dates: [Date], keep: Int = 10, calendar: Calendar) -> Set<Date> {
    let newestFirst = Set(dates).sorted(by: >)
    var kept = Set(newestFirst.prefix(keep)), months = Set<DateComponents>()
    for date in newestFirst where months.insert(calendar.dateComponents([.year, .month], from: date)).inserted { kept.insert(date) }
    return Set(newestFirst).subtracting(kept)
  }
}
