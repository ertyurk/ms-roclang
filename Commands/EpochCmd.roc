import pf.Stdout
import pf.Utc
import ../Lib/Calendar as Calendar

## `ms epoch`
EpochCmd :: [].{
	summary : Str
	summary = "Convert between epoch timestamps and human-readable dates"

	usage : Str
	usage = "ms epoch [TIMESTAMP|now|YYYY-MM-DD]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[] | ["now"] => {
			millis = now_millis!()
			seconds = millis // 1000

			Stdout.line!("Epoch:   ${seconds.to_str()}\nMillis:  ${millis.to_str()}\nUTC:     ${Calendar.format_utc(seconds)}")
		}
		[input] => {
			report = describe(input, now_millis!() // 1000)?
			Stdout.line!(report)
		}
		_ => Err(Usage(usage))
	}

	## Explain a timestamp (seconds or milliseconds), or turn a date into one.
	## `now` is the current time in seconds, used for the relative line.
	describe : Str, I64 -> Try(Str, [InvalidInput(Str)])
	describe = |input, now| match I64.from_str(input) {
		Ok(timestamp) => {
			# Anything this large would be the year 33658 in seconds, so it is milliseconds.
			(seconds, unit) = if timestamp > 1_000_000_000_000 { (timestamp // 1000, "milliseconds") } else { (timestamp, "seconds") }

			if seconds < first_second or seconds > last_second {
				return Err(InvalidInput("Invalid epoch timestamp"))
			}

			age = now - seconds
			relative = if age > 0 { "Ago:     ${format_duration(age)}" } else { "In:      ${format_duration(-age)}" }

			Ok("Input:   ${timestamp.to_str()} (${unit})\nUTC:     ${Calendar.format_utc(seconds)}\n${relative}")
		}
		Err(BadNumStr) => {
			seconds = Calendar.parse_utc(input) ? |_| InvalidInput("Could not parse input. Use epoch number, 'now', or YYYY-MM-DD")
			Ok("Epoch:   ${seconds.to_str()}\nMillis:  ${(seconds * 1000).to_str()}")
		}
	}

	## A span of seconds as days, hours and minutes, leaving out leading zero units.
	format_duration : I64 -> Str
	format_duration = |total_seconds| {
		days = total_seconds // 86_400
		hours = (total_seconds % 86_400) // 3600
		minutes = (total_seconds % 3600) // 60

		if days > 0 {
			"${days.to_str()}d ${hours.to_str()}h ${minutes.to_str()}m"
		} else if hours > 0 {
			"${hours.to_str()}h ${minutes.to_str()}m"
		} else {
			"${minutes.to_str()}m"
		}
	}
}

## 0001-01-01 00:00:00 UTC
first_second : I64
first_second = -62_135_596_800

## 9999-12-31 23:59:59 UTC
last_second : I64
last_second = 253_402_300_799

now_millis! : () => I64
now_millis! = || Utc.now!().to_millis_since_epoch().to_i64_wrap()

expect EpochCmd.describe("0", 3600) == Ok("Input:   0 (seconds)\nUTC:     1970-01-01 00:00:00 UTC\nAgo:     1h 0m")
expect EpochCmd.describe("1700000000000", 1_700_000_000) == Ok("Input:   1700000000000 (milliseconds)\nUTC:     2023-11-14 22:13:20 UTC\nIn:      0m")
expect EpochCmd.describe("1700000000", 1_699_913_600) == Ok("Input:   1700000000 (seconds)\nUTC:     2023-11-14 22:13:20 UTC\nIn:      1d 0h 0m")
expect EpochCmd.describe("2024-01-01", 0) == Ok("Epoch:   1704067200\nMillis:  1704067200000")
expect EpochCmd.describe("2024-01-01 00:01:00", 0) == Ok("Epoch:   1704067260\nMillis:  1704067260000")
expect EpochCmd.describe("999999999999", 0) == Err(InvalidInput("Invalid epoch timestamp"))
expect EpochCmd.describe("yesterday", 0) == Err(InvalidInput("Could not parse input. Use epoch number, 'now', or YYYY-MM-DD"))
expect EpochCmd.format_duration(90_061) == "1d 1h 1m"
expect EpochCmd.format_duration(3660) == "1h 1m"
expect EpochCmd.format_duration(59) == "0m"
