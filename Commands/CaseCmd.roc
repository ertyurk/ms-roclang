import ../Cli/Clipboard as Clipboard
import ../Cli/Input as Input
import ../Lib/Ascii as Ascii
import ../Lib/Text as Text

## `ms case`
##
## Case rules are ASCII-only: non-ASCII letters are kept inside words but are
## never re-cased and never start a new word.
CaseCmd :: [].{
	summary : Str
	summary = "Convert text case (upper/lower/title/camel/snake/kebab)"

	usage : Str
	usage = "ms case <upper|lower|title|camel|pascal|snake|kebab|constant> [TEXT]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[kind, .. as rest] => {
			text = Input.required_text!(rest, "No text provided")?
			converted = convert(kind, text)?
			Clipboard.copy_and_print!(converted)
		}
		[] => Err(Usage(usage))
	}

	convert : Str, Str -> Try(Str, [InvalidInput(Str)])
	convert = |kind, text| {
		words = split_words(text)

		match kind.with_ascii_lowercased() {
			"upper" => Ok(text.with_ascii_uppercased())
			"lower" => Ok(text.with_ascii_lowercased())
			"title" => Ok(Str.join_with(Text.words(text).map(capitalize), " "))
			"camel" => match words {
				[first, .. as rest] => Ok(first.with_ascii_lowercased().concat(Str.join_with(rest.map(capitalize), "")))
				[] => Ok("")
			}
			"pascal" => Ok(Str.join_with(words.map(capitalize), ""))
			"snake" => Ok(Str.join_with(words.map(|word| word.with_ascii_lowercased()), "_"))
			"kebab" => Ok(Str.join_with(words.map(|word| word.with_ascii_lowercased()), "-"))
			"constant" => Ok(Str.join_with(words.map(|word| word.with_ascii_uppercased()), "_"))
			_ => Err(InvalidInput("Invalid case type. Use: upper, lower, title, camel, pascal, snake, kebab, constant"))
		}
	}
}

## Split text into words at punctuation and whitespace, at lower-to-upper
## transitions (`fooBar`), and between letters and digits (`v2`).
split_words : Str -> List(Str)
split_words = |text| {
	var $words = []
	var $current = []

	for byte in text.to_utf8() {
		if is_word_byte(byte) {
			starts_new_word = match $current.last() {
				Ok(previous) => is_boundary(previous, byte)
				Err(ListWasEmpty) => False
			}

			if starts_new_word {
				$words = $words.append($current)
				$current = [byte]
			} else {
				$current = $current.append(byte)
			}
		} else if !$current.is_empty() {
			$words = $words.append($current)
			$current = []
		}
	}

	finished = if $current.is_empty() { $words } else { $words.append($current) }
	finished.map(|word| Str.from_utf8_lossy(word))
}

is_word_byte : U8 -> Bool
is_word_byte = |byte| Ascii.is_alphanumeric(byte) or byte >= 0x80

is_boundary : U8, U8 -> Bool
is_boundary = |previous, byte|
	(Ascii.is_lower(previous) and Ascii.is_upper(byte))
		or (Ascii.is_digit(previous) and Ascii.is_alpha(byte))
		or (Ascii.is_alpha(previous) and Ascii.is_digit(byte))

## First letter uppercase, the rest lowercase.
capitalize : Str -> Str
capitalize = |word| match word.to_utf8() {
	[first, .. as rest] => Str.from_utf8_lossy(rest.map(Ascii.to_lower).prepend(Ascii.to_upper(first)))
	[] => ""
}

expect CaseCmd.convert("upper", "hello world") == Ok("HELLO WORLD")
expect CaseCmd.convert("lower", "Hello World") == Ok("hello world")
expect CaseCmd.convert("title", "hello wORLD") == Ok("Hello World")
expect CaseCmd.convert("camel", "hello world") == Ok("helloWorld")
expect CaseCmd.convert("pascal", "hello world") == Ok("HelloWorld")
expect CaseCmd.convert("snake", "hello world") == Ok("hello_world")
expect CaseCmd.convert("kebab", "hello world") == Ok("hello-world")
expect CaseCmd.convert("constant", "hello world") == Ok("HELLO_WORLD")
expect CaseCmd.convert("snake", "hello123World") == Ok("hello_123_world")
expect CaseCmd.convert("camel", "hello-world-2023") == Ok("helloWorld2023")
expect CaseCmd.convert("pascal", "api_v2_endpoint") == Ok("ApiV2Endpoint")
expect CaseCmd.convert("KEBAB", "someHTTPServer") == Ok("some-httpserver")
expect CaseCmd.convert("camel", "") == Ok("")
expect CaseCmd.convert("shouty", "x") == Err(InvalidInput("Invalid case type. Use: upper, lower, title, camel, pascal, snake, kebab, constant"))
