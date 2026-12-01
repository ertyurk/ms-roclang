import pf.Stdout
import ../Lib/Ascii as Ascii
import ../Lib/Calendar as Calendar

## `ms date`
DateCmd :: [].{
	summary : Str
	summary = "Date arithmetic (add/subtract days)"

	usage : Str
	usage = "ms date <add|sub> <DATE> <DAYS>   (DATE is DDMMYYYY, DD/MM/YYYY or DD-MM-YYYY)"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		["add", date, days_text] => {
			days = parse_days(days_text)?
			shifted = shift(date, days)?
			Stdout.line!(shifted)
		}
		["sub", date, days_text] => {
			days = parse_days(days_text)?
			shifted = shift(date, -days)?
			Stdout.line!(shifted)
		}
		_ => Err(Usage(usage))
	}

	## Move a date by a number of days and print it as `DD/MM/YYYY (Weekday)`.
	shift : Str, I64 -> Try(Str, [InvalidInput(Str)])
	shift = |date_text, days| {
		date = parse_date(date_text)?
		shifted_days = Calendar.to_days(date) + days
		{ year, month, day } = Calendar.from_days(shifted_days)

		Ok("${Calendar.two_digits(day)}/${Calendar.two_digits(month)}/${year.to_str()} (${Calendar.weekday(shifted_days)})")
	}
}

parse_days : Str -> Try(I64, [ParseError(Str)])
parse_days = |text| I64.from_str(text).map_err(|_| ParseError("'${text}' is not a whole number of days"))

parse_date : Str -> Try(Calendar.Date, [InvalidInput(Str)])
parse_date = |text| {
	digits = text.to_utf8()
	parts = if digits.len() == 8 and digits.all(Ascii.is_digit) {
		# DDMMYYYY
		[digits.take_first(2), digits.sublist({ start: 2, len: 2 }), digits.drop_first(4)].map(|part| Str.from_utf8_lossy(part))
	} else if text.contains("/") {
		text.split_on("/")
	} else {
		text.split_on("-")
	}

	match parts.map_try(I64.from_str) {
		Ok([day, month, year]) => {
			date = { year, month, day }
			if Calendar.is_valid(date) {
				Ok(date)
			} else {
				Err(InvalidInput("Invalid date"))
			}
		}
		_ => Err(InvalidInput("Invalid date format. Use DDMMYYYY, DD/MM/YYYY, or DD-MM-YYYY"))
	}
}

expect DateCmd.shift("01/01/2024", 10) == Ok("11/01/2024 (Thursday)")
expect DateCmd.shift("01012024", 31) == Ok("01/02/2024 (Thursday)")
expect DateCmd.shift("01-03-2024", -1) == Ok("29/02/2024 (Thursday)")
expect DateCmd.shift("31/12/2023", 1) == Ok("01/01/2024 (Monday)")
expect DateCmd.shift("15/06/2024", 0) == Ok("15/06/2024 (Saturday)")
expect DateCmd.shift("31/02/2024", 1) == Err(InvalidInput("Invalid date"))
expect DateCmd.shift("2024-01-01-01", 1) == Err(InvalidInput("Invalid date format. Use DDMMYYYY, DD/MM/YYYY, or DD-MM-YYYY"))
expect DateCmd.shift("soon", 1) == Err(InvalidInput("Invalid date format. Use DDMMYYYY, DD/MM/YYYY, or DD-MM-YYYY"))
