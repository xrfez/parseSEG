## The two-digit year pivot shared by every reader and converter (SEG-D
## general headers, SEG-Y Rev 0 trace headers, SEG-2 dates, SEG P1 records),
## and the civil-date arithmetic of their timestamps. Not re-exported.

from std/math import floorDiv, floorMod

func fullYear*(year: int): int {.inline.} =
  ## A two-digit year (0-99) as 1950-2049; any other year unchanged.
  if year in 0 .. 49:
    2000 + year
  elif year in 50 .. 99:
    1900 + year
  else:
    year

func daysFromCivil*(y, m, d: int): int64 {.inline.} =
  ## Days since 1970-01-01 of a proleptic Gregorian date (H. Hinnant's
  ## algorithm), integer only: what `std/times` gives, without building a
  ## `DateTime` (the SEG-Y keys make one date per trace).
  let yy =
    if m <= 2:
      y - 1
    else:
      y
  let era = (if yy >= 0: yy else: yy - 399) div 400
  let yoe = yy - era * 400
  let mp = (m + 9) mod 12
  let doy = (153 * mp + 2) div 5 + d - 1
  let doe = yoe * 365 + yoe div 4 - yoe div 100 + doy
  int64(era) * 146097 + int64(doe) - 719468

func utcFields*(
    unixSeconds: int64
): tuple[year, month, monthday, yearday, hour, minute, second: int] =
  ## Gregorian UTC fields, with a zero-based day of year. Like `fromUnix(...).utc`
  ## without the standard library's per-thread timezone object.
  const SecondsPerDay = 86_400'i64
  let epochDay = floorDiv(unixSeconds, SecondsPerDay)
  let secondOfDay = int(floorMod(unixSeconds, SecondsPerDay))

  # Inverse of daysFromCivil, counting 400-year eras from a March boundary.
  let marchDay = epochDay + 719468
  let era = floorDiv(marchDay, 146097'i64)
  let dayOfEra = marchDay - era * 146097
  let yearOfEra =
    (dayOfEra - dayOfEra div 1460 + dayOfEra div 36524 - dayOfEra div 146096) div 365
  let marchDayOfYear =
    dayOfEra - (365 * yearOfEra + yearOfEra div 4 - yearOfEra div 100)
  let marchMonth = int((5 * marchDayOfYear + 2) div 153)
  result.month = (marchMonth + 2) mod 12 + 1
  result.monthday = int(marchDayOfYear) - (153 * marchMonth + 2) div 5 + 1
  result.year = int(era * 400 + yearOfEra + ord(result.month <= 2))
  result.yearday = int(epochDay - daysFromCivil(result.year, 1, 1))
  result.hour = secondOfDay div 3600
  result.minute = secondOfDay div 60 mod 60
  result.second = secondOfDay mod 60
