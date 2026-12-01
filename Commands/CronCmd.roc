import pf.Stdout
import ../Lib/Text as Text

## `ms cron`
CronCmd :: [].{
	summary : Str
	summary = "Describe a cron expression in English"

	usage : Str
	usage = "ms cron <EXPR>   (five fields: minute hour day-of-month month day-of-week)"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[expression] => {
			description = describe(expression)?
			Stdout.line!(description)
		}
		_ => Err(Usage(usage))
	}

	describe : Str -> Try(Str, [InvalidInput(Str)])
	describe = |expression| match Text.words(expression) {
		[minute_field, hour_field, day_field, month_field, weekday_field] => {
			minute = describe_field(minute_field, "minute", 0, 59)?
			hour = describe_field(hour_field, "hour", 0, 23)?
			day = describe_field(day_field, "day-of-month", 1, 31)?

			time = match (minute_field, hour_field) {
				("*", "*") => "Every minute"
				(_, "*") => "At ${minute} of every hour"
				("*", _) => "Every minute at ${hour}"
				_ => "At ${minute}, ${hour}"
			}
			# Each remaining field only narrows the schedule when it is not a wildcard.
			constraints = [
				(day_field, "on ${day}"),
				(month_field, "in ${describe_month(month_field)}"),
				(weekday_field, "on ${describe_weekday(weekday_field)}"),
			]
			narrowing = constraints.keep_if(|(field, _)| field != "*").map(|(_, phrase)| phrase)

			Ok(Str.join_with(narrowing.prepend(time), ", "))
		}
		_ => Err(InvalidInput("Cron expression must have 5 fields: minute hour day-of-month month day-of-week"))
	}
}

## Describe a numeric field: a wildcard, a step (`*/5`), a list, a range, or one value.
describe_field : Str, Str, U32, U32 -> Try(Str, [InvalidInput(Str)])
describe_field = |field, name, lowest, highest| match field {
	"*" => Ok("every ${name}")
	"*/${step_text}" => {
		step = U32.from_str(step_text) ? |_| InvalidInput("Invalid step in ${name}")
		Ok("every ${step.to_str()} ${name}s")
	}
	_ =>
		if field.contains(",") {
			Ok("${name} ${Str.join_with(field.split_on(","), ", ")}")
		} else {
			match field.split_on("-") {
				[first, last] => Ok("${name} ${first}-${last}")
				_ => {
					value = U32.from_str(field) ? |_| InvalidInput("Invalid value '${field}' for ${name}")

					if value < lowest or value > highest {
						Err(InvalidInput("${name} value ${value.to_str()} out of range ${lowest.to_str()}-${highest.to_str()}"))
					} else {
						Ok("${name} ${value.to_str()}")
					}
				}
			}
		}
}

describe_month : Str -> Str
describe_month = |field| {
	names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

	match U64.from_str(field) {
		Ok(number) if number >= 1 and number <= 12 => names.get(number - 1) ?? field
		_ => if field == "*" { "every month" } else { "month ${field}" }
	}
}

describe_weekday : Str -> Str
describe_weekday = |field| {
	names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

	match U64.from_str(field) {
		Ok(number) if number <= 6 => names.get(number) ?? field
		_ => if field == "*" { "every day" } else { "day ${field}" }
	}
}

expect CronCmd.describe("* * * * *") == Ok("Every minute")
expect CronCmd.describe("30 * * * *") == Ok("At minute 30 of every hour")
expect CronCmd.describe("* 9 * * *") == Ok("Every minute at hour 9")
expect CronCmd.describe("0 9 * * 1") == Ok("At minute 0, hour 9, on Monday")
expect CronCmd.describe("*/15 9-17 1,15 6 *") == Ok("At every 15 minutes, hour 9-17, on day-of-month 1, 15, in June")
expect CronCmd.describe("0 0 1 13 9") == Ok("At minute 0, hour 0, on day-of-month 1, in month 13, on day 9")
expect CronCmd.describe("* * *") == Err(InvalidInput("Cron expression must have 5 fields: minute hour day-of-month month day-of-week"))
expect CronCmd.describe("60 * * * *") == Err(InvalidInput("minute value 60 out of range 0-59"))
expect CronCmd.describe("*/x * * * *") == Err(InvalidInput("Invalid step in minute"))
expect CronCmd.describe("a * * * *") == Err(InvalidInput("Invalid value 'a' for minute"))
