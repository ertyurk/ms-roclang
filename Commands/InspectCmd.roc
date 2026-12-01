import pf.Stdout
import ../Cli/Input as Input
import ../Lib/Hex as Hex
import ../Lib/Text as Text
import ../Lib/Utf8 as Utf8

## `ms inspect`
InspectCmd :: [].{
	summary : Str
	summary = "Inspect text: byte length, char count, lines, words"

	usage : Str
	usage = "ms inspect [TEXT]"

	run! : List(Str) => Try({}, _)
	run! = |args| {
		text = Input.required_text!(args, "No text provided")?
		Stdout.line!(report(text))
	}

	## Counts for the text, followed by its non-ASCII characters when there are any.
	report : Str -> Str
	report = |text| {
		characters = Utf8.chars(text)
		byte_count = text.count_utf8_bytes()
		counts = [
			"Bytes:      ${byte_count.to_str()}",
			"Characters: ${characters.len().to_str()}",
			"Lines:      ${Text.lines(text).len().to_str()}",
			"Words:      ${Text.words(text).len().to_str()}",
		]
		# Only text with multi-byte characters has more bytes than characters.
		details = if byte_count == characters.len() { [] } else { code_point_lines(characters) }

		Str.join_with(counts.concat(details), "\n")
	}
}

## How many characters are checked for being non-ASCII.
listing_limit : U64
listing_limit = 50

## One line per non-ASCII character: its position, code point and the character itself.
code_point_lines : List(Str) -> List(Str)
code_point_lines = |characters| {
	listing = characters
		.take_first(listing_limit)
		.map_with_index(|character, position| (position, character))
		.keep_if(|(_, character)| character.count_utf8_bytes() > 1)
		.map(|(position, character)| "  [${position.to_str()}] U+${code_point_hex(character)} ${character}")
	footer = if characters.len() > listing_limit { ["  ... (truncated)"] } else { [] }

	["", "Codepoints:"].concat(listing).concat(footer)
}

## At least four uppercase hex digits, as in `U+00E9`.
code_point_hex : Str -> Str
code_point_hex = |character| Text.pad_left(Hex.from_u32(Utf8.code_point(character)).with_ascii_uppercased(), 4, "0")

expect InspectCmd.report("hello world") == "Bytes:      11\nCharacters: 11\nLines:      1\nWords:      2"
expect InspectCmd.report("") == "Bytes:      0\nCharacters: 0\nLines:      0\nWords:      0"
expect InspectCmd.report("a\nb c\n") == "Bytes:      6\nCharacters: 6\nLines:      2\nWords:      3"
expect InspectCmd.report("héllo") == "Bytes:      6\nCharacters: 5\nLines:      1\nWords:      1\n\nCodepoints:\n  [1] U+00E9 é"
expect InspectCmd.report("hi 🔥") == "Bytes:      7\nCharacters: 4\nLines:      1\nWords:      2\n\nCodepoints:\n  [3] U+1F525 🔥"
