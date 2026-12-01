import Text

## Proleptic Gregorian calendar arithmetic over days and seconds since the Unix epoch.
##
## The day conversions are Howard Hinnant's `days_from_civil` / `civil_from_days`
## algorithms, which count years from March so the leap day falls at the end.
Calendar :: [].{
	Date : { year : I64, month : I64, day : I64 }

	is_valid : Date -> Bool
	is_valid = |{ year, month, day }|
		month >= 1 and month <= 12 and day >= 1 and day <= days_in_month(year, month)

	## Days from 1970-01-01 to `date` (negative before the epoch).
	to_days : Date -> I64
	to_days = |{ year, month, day }| {
		march_year = if month <= 2 { year - 1 } else { year }
		era = march_year.div_floor_by(400)
		year_of_era = march_year - era * 400
		march_month = if month > 2 { month - 3 } else { month + 9 }
		day_of_year = (153 * march_month + 2) // 5 + day - 1
		day_of_era = year_of_era * 365 + year_of_era // 4 - year_of_era // 100 + day_of_year

		era * 146_097 + day_of_era - 719_468
	}

	## The date that is `days` days after 1970-01-01.
	from_days : I64 -> Date
	from_days = |days| {
		shifted = days + 719_468
		era = shifted.div_floor_by(146_097)
		day_of_era = shifted - era * 146_097
		year_of_era = (day_of_era - day_of_era // 1460 + day_of_era // 36_524 - day_of_era // 146_096) // 365
		day_of_year = day_of_era - (365 * year_of_era + year_of_era // 4 - year_of_era // 100)
		march_month = (5 * day_of_year + 2) // 153
		day = day_of_year - (153 * march_month + 2) // 5 + 1
		month = if march_month < 10 { march_month + 3 } else { march_month - 9 }
		march_year = year_of_era + era * 400
		year = if month <= 2 { march_year + 1 } else { march_year }

		{ year, month, day }
	}

	## English weekday name for a day count since the epoch (day 0 was a Thursday).
	weekday : I64 -> Str
	weekday = |days| match (days + 4).mod_by(7) {
		0 => "Sunday"
		1 => "Monday"
		2 => "Tuesday"
		3 => "Wednesday"
		4 => "Thursday"
		5 => "Friday"
		_ => "Saturday"
	}

	## `2024-01-11 09:30:00 UTC` for a count of seconds since the epoch.
	format_utc : I64 -> Str
	format_utc = |epoch_seconds| {
		{ year, month, day } = from_days(epoch_seconds.div_floor_by(86_400))
		second_of_day = epoch_seconds.mod_by(86_400)
		hour = second_of_day // 3600
		minute = second_of_day % 3600 // 60
		second = second_of_day % 60
		date = "${Text.pad_left(year.to_str(), 4, "0")}-${two_digits(month)}-${two_digits(day)}"

		"${date} ${two_digits(hour)}:${two_digits(minute)}:${two_digits(second)} UTC"
	}

	## Seconds since the epoch for `YYYY-MM-DD` or `YYYY-MM-DD HH:MM:SS`, read as UTC.
	parse_utc : Str -> Try(I64, [InvalidDate])
	parse_utc = |text| match text {
		"${date} ${time}" => {
			days = parse_iso_date(date)?
			seconds = parse_time(time)?
			Ok(days * 86_400 + seconds)
		}
		date => {
			days = parse_iso_date(date)?
			Ok(days * 86_400)
		}
	}

	## Zero-pad a calendar field to two digits.
	two_digits : I64 -> Str
	two_digits = |value| Text.pad_left(value.to_str(), 2, "0")
}

days_in_month : I64, I64 -> I64
days_in_month = |year, month| match month {
	2 => if is_leap_year(year) { 29 } else { 28 }
	4 | 6 | 9 | 11 => 30
	_ => 31
}

is_leap_year : I64 -> Bool
is_leap_year = |year| (year % 4 == 0 and year % 100 != 0) or year % 400 == 0

## Days since the epoch for `YYYY-MM-DD`.
parse_iso_date : Str -> Try(I64, [InvalidDate])
parse_iso_date = |text| match text {
	"${year_text}-${month_text}-${day_text}" => {
		year = I64.from_str(year_text) ? |_| InvalidDate
		month = I64.from_str(month_text) ? |_| InvalidDate
		day = I64.from_str(day_text) ? |_| InvalidDate
		date = { year, month, day }

		if Calendar.is_valid(date) {
			Ok(Calendar.to_days(date))
		} else {
			Err(InvalidDate)
		}
	}
	_ => Err(InvalidDate)
}

## Seconds since midnight for `HH:MM:SS`.
parse_time : Str -> Try(I64, [InvalidDate])
parse_time = |text| match text {
	"${hour_text}:${minute_text}:${second_text}" => {
		hour = I64.from_str(hour_text) ? |_| InvalidDate
		minute = I64.from_str(minute_text) ? |_| InvalidDate
		second = I64.from_str(second_text) ? |_| InvalidDate

		if hour >= 0 and hour < 24 and minute >= 0 and minute < 60 and second >= 0 and second < 60 {
			Ok(hour * 3600 + minute * 60 + second)
		} else {
			Err(InvalidDate)
		}
	}
	_ => Err(InvalidDate)
}

expect Calendar.to_days({ year: 1970, month: 1, day: 1 }) == 0
expect Calendar.to_days({ year: 2024, month: 1, day: 1 }) == 19_723
expect Calendar.from_days(19_723) == { year: 2024, month: 1, day: 1 }
expect Calendar.from_days(-1) == { year: 1969, month: 12, day: 31 }
expect Calendar.from_days(Calendar.to_days({ year: 2024, month: 2, day: 29 })) == { year: 2024, month: 2, day: 29 }
expect Calendar.is_valid({ year: 2024, month: 2, day: 29 })
expect !Calendar.is_valid({ year: 2023, month: 2, day: 29 })
expect !Calendar.is_valid({ year: 2024, month: 13, day: 1 })
expect Calendar.weekday(0) == "Thursday"
expect Calendar.weekday(19_723) == "Monday"
expect Calendar.format_utc(0) == "1970-01-01 00:00:00 UTC"
expect Calendar.format_utc(1_700_000_000) == "2023-11-14 22:13:20 UTC"
expect Calendar.parse_utc("2023-11-14 22:13:20") == Ok(1_700_000_000)
expect Calendar.parse_utc("2024-01-01") == Ok(1_704_067_200)
expect Calendar.parse_utc("2024-02-30") == Err(InvalidDate)
expect Calendar.parse_utc("tomorrow") == Err(InvalidDate)
