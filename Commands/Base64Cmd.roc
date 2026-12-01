import pf.Stdout
import ../Cli/Input as Input
import ../Lib/Base64 as Base64

## `ms base64`
Base64Cmd :: [].{
	summary : Str
	summary = "Base64 encode or decode text"

	usage : Str
	usage = "ms base64 <encode|decode> [TEXT]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		["encode", .. as rest] => {
			text = Input.required_text!(rest, "No text provided")?
			Stdout.line!(Base64.encode(text.to_utf8()))
		}
		["decode", .. as rest] => {
			text = Input.required_text!(rest, "No text provided")?
			decoded = decode(text)?
			Stdout.line!(decoded)
		}
		_ => Err(Usage(usage))
	}

	## Decode Base64 into text. The decoded bytes have to be valid UTF-8.
	decode : Str -> Try(Str, [InvalidInput(Str)])
	decode = |text| {
		bytes = Base64.decode(text) ? |problem| InvalidInput(describe(problem))
		Str.from_utf8(bytes).map_err(|_| InvalidInput("Invalid UTF-8 sequence in decoded data"))
	}
}

describe : [InvalidCharacter(Str), TooMuchPadding] -> Str
describe = |problem| match problem {
	InvalidCharacter(char) => "Invalid character '${char}' in base64 string"
	TooMuchPadding => "Too many padding characters"
}

expect Base64Cmd.decode("aGVsbG8=") == Ok("hello")
expect Base64Cmd.decode("8J+UpQ==") == Ok("🔥")
expect Base64Cmd.decode("a*b=") == Err(InvalidInput("Invalid character '*' in base64 string"))
expect Base64Cmd.decode("QQ===") == Err(InvalidInput("Too many padding characters"))
expect Base64Cmd.decode("/w==") == Err(InvalidInput("Invalid UTF-8 sequence in decoded data"))
