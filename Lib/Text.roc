import Ascii

## Small string helpers the builtin `Str` does not provide.
Text :: [].{
	## Lines without their terminators. A trailing newline does not start a new line,
	## and `\r\n` endings are handled (same rules as Rust's `str::lines`).
	lines : Str -> List(Str)
	lines = |text| {
		pieces = text.split_on("\n")
		kept = if text.is_empty() or text.ends_with("\n") { pieces.drop_last(1) } else { pieces }
		kept.map(|line| line.drop_suffix("\r"))
	}

	## Words separated by any run of ASCII whitespace.
	words : Str -> List(Str)
	words = |text|
		text.to_utf8()
			.split_if(Ascii.is_whitespace)
			.drop_if(|word| word.is_empty())
			.map(|word| Str.from_utf8_lossy(word))

	## Right-align `text` to `width` bytes by repeating `fill` on the left.
	pad_left : Str, U64, Str -> Str
	pad_left = |text, width, fill| {
		len = text.count_utf8_bytes()
		if len >= width {
			text
		} else {
			fill.repeat(width - len).concat(text)
		}
	}

	## Left-align `text` to `width` bytes by repeating `fill` on the right.
	pad_right : Str, U64, Str -> Str
	pad_right = |text, width, fill| {
		len = text.count_utf8_bytes()
		if len >= width {
			text
		} else {
			text.concat(fill.repeat(width - len))
		}
	}

	## Order two strings by code point. UTF-8 bytes sort like code points,
	## so comparing bytes is enough.
	compare : Str, Str -> [Before, Same, After]
	compare = |left, right| {
		left_bytes = left.to_utf8()
		right_bytes = right.to_utf8()
		first_difference =
			left_bytes
				.map2(right_bytes, |a, b| a.order_relative_to(b))
				.find_first(|order| order != Same)

		match first_difference {
			Ok(order) => order
			Err(NotFound) => left_bytes.len().order_relative_to(right_bytes.len())
		}
	}
}

expect Text.lines("a\nb\r\nc\n") == ["a", "b", "c"]
expect Text.lines("") == []
expect Text.lines("one") == ["one"]
expect Text.words("  hello\tbig\n world ") == ["hello", "big", "world"]
expect Text.pad_left("7", 2, "0") == "07"
expect Text.pad_left("123", 2, "0") == "123"
expect Text.pad_right("ab", 4, " ") == "ab  "
expect Text.compare("apple", "banana") == Before
expect Text.compare("b", "ab") == After
expect Text.compare("ab", "abc") == Before
expect Text.compare("same", "same") == Same
