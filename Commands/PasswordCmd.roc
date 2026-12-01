import pf.Random
import ../Cli/Clipboard as Clipboard

## `ms password`
PasswordCmd :: [].{
	summary : Str
	summary = "Generate a cryptographically secure random password"

	usage : Str
	usage = "ms password [LENGTH]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[] => generate!(16)
		[length_text] => {
			length = parse_length(length_text)?
			generate!(length)
		}
		_ => Err(Usage(usage))
	}

	parse_length : Str -> Try(U64, [InvalidInput(Str)])
	parse_length = |text| match U64.from_str(text) {
		Ok(0) => Err(InvalidInput("Password length must be greater than 0"))
		Ok(length) if length > 1000 => Err(InvalidInput("Password length must be 1000 or less"))
		Ok(length) => Ok(length)
		Err(BadNumStr) => Err(InvalidInput("Length must be a number"))
	}

	## One password character per random number.
	from_random : List(U64) -> Str
	from_random = |numbers| {
		alphabet = characters.to_utf8()
		# With 58 characters and 64 random bits, the modulo bias is far below anything measurable.
		picked = numbers.map(|number| alphabet.get(number % alphabet.len()) ?? '=')

		Str.from_utf8_lossy(picked)
	}
}

## Letters and digits without the look-alikes (I, O, l, i, o, 0, 1), plus three symbols.
characters : Str
characters = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789+/="

## Every character comes from its own request to the operating system's
## random number generator, so there is no generator state to get wrong.
generate! : U64 => Try({}, _)
generate! = |length| {
	var $numbers = []

	while $numbers.len() < length {
		number = Random.seed_u64!() ? |_| Failed("Could not read random numbers from the operating system")
		$numbers = $numbers.append(number)
	}

	Clipboard.copy_and_print!(PasswordCmd.from_random($numbers))
}

expect PasswordCmd.parse_length("16") == Ok(16)
expect PasswordCmd.parse_length("1000") == Ok(1000)
expect PasswordCmd.parse_length("0") == Err(InvalidInput("Password length must be greater than 0"))
expect PasswordCmd.parse_length("1001") == Err(InvalidInput("Password length must be 1000 or less"))
expect PasswordCmd.parse_length("long") == Err(InvalidInput("Length must be a number"))
expect PasswordCmd.from_random([0, 1, 57, 58]) == "AB=A"
expect PasswordCmd.from_random([]) == ""
