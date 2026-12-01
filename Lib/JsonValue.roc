import Ascii
import Hex
import Utf8

## A JSON document as a tree, with a parser and two printers.
##
## The builtin `Json` module decodes into a type you name up front. Tools like
## `ms json pretty` have to accept any document, so they need this dynamic
## representation instead. Numbers keep their source text, which makes
## re-printing lossless, and object members keep their source order.
JsonValue := [
	Null,
	Boolean(Bool),
	Number(Str),
	String(Str),
	Array(List(JsonValue)),
	Object(List((Str, JsonValue))),
].{
	parse : Str -> Try(JsonValue, [InvalidJson(Str)])
	parse = |text| {
		bytes = text.to_utf8()
		parsed = parse_value(bytes, skip_whitespace(bytes, 0))?
		end = skip_whitespace(bytes, parsed.next)

		if end == bytes.len() {
			Ok(parsed.value)
		} else {
			Err(InvalidJson("trailing characters at byte ${end.to_str()}"))
		}
	}

	## Print on one line with no optional whitespace.
	to_compact : JsonValue -> Str
	to_compact = |value| match value {
		Null => "null"
		Boolean(flag) => if (flag) "true" else "false"
		Number(lexeme) => lexeme
		String(text) => quote(text)
		Array(items) => "[${Str.join_with(items.map(to_compact), ",")}]"
		Object(members) => {
			pairs = members.map(|(key, member)| "${quote(key)}:${to_compact(member)}")
			"{${Str.join_with(pairs, ",")}}"
		}
	}

	## Print with two-space indentation. Empty arrays and objects stay on one line.
	to_pretty : JsonValue -> Str
	to_pretty = |value| pretty(value, 0)

	## The JSON string literal for `text`, quotes included.
	quote : Str -> Str
	quote = |text| "\"${Str.from_utf8_lossy(text.to_utf8().join_map(escape_byte))}\""

	## Look up a member of an object by key.
	get : JsonValue, Str -> Try(JsonValue, [KeyNotFound])
	get = |value, key| match value {
		Object(members) => match members.find_first(|(name, _)| name == key) {
			Ok((_, member)) => Ok(member)
			Err(NotFound) => Err(KeyNotFound)
		}
		_ => Err(KeyNotFound)
	}

	## The value as an integer, if it is a number without fraction or exponent.
	to_i64 : JsonValue -> Try(I64, [NotAnInteger])
	to_i64 = |value| match value {
		Number(lexeme) => I64.from_str(lexeme).map_err(|_| NotAnInteger)
		_ => Err(NotAnInteger)
	}
}

# Printing

pretty : JsonValue, U64 -> Str
pretty = |value, depth| {
	inner_indent = "  ".repeat(depth + 1)
	outer_indent = "  ".repeat(depth)

	match value {
		Array([]) => "[]"
		Object([]) => "{}"
		Array(items) => {
			lines = items.map(|item| "${inner_indent}${pretty(item, depth + 1)}")
			"[\n${Str.join_with(lines, ",\n")}\n${outer_indent}]"
		}
		Object(members) => {
			lines = members.map(|(key, member)| "${inner_indent}${JsonValue.quote(key)}: ${pretty(member, depth + 1)}")
			"{\n${Str.join_with(lines, ",\n")}\n${outer_indent}}"
		}
		scalar => JsonValue.to_compact(scalar)
	}
}

escape_byte : U8 -> List(U8)
escape_byte = |byte| match byte {
	'"' => ['\\', '"']
	'\\' => ['\\', '\\']
	'\n' => ['\\', 'n']
	'\r' => ['\\', 'r']
	'\t' => ['\\', 't']
	_ => if byte < 0x20 { "\\u00${Hex.encode([byte])}".to_utf8() } else { [byte] }
}

# Parsing
#
# Every parser takes the input bytes and the index to start at, and returns
# what it parsed together with the index of the first byte after it.

Parsed : { value : JsonValue, next : U64 }

parse_value : List(U8), U64 -> Try(Parsed, [InvalidJson(Str)])
parse_value = |bytes, start| match bytes.get(start) {
	Ok('{') => {
		first = skip_whitespace(bytes, start + 1)
		if bytes.get(first) == Ok('}') {
			Ok({ value: Object([]), next: first + 1 })
		} else {
			parse_members(bytes, first, [])
		}
	}
	Ok('[') => {
		first = skip_whitespace(bytes, start + 1)
		if bytes.get(first) == Ok(']') {
			Ok({ value: Array([]), next: first + 1 })
		} else {
			parse_elements(bytes, first, [])
		}
	}
	Ok('"') => {
		string = parse_string(bytes, start + 1)?
		Ok({ value: String(string.text), next: string.next })
	}
	Ok('t') => parse_literal(bytes, start, "true", Boolean(True))
	Ok('f') => parse_literal(bytes, start, "false", Boolean(False))
	Ok('n') => parse_literal(bytes, start, "null", Null)
	Ok(_) => parse_number(bytes, start)
	Err(OutOfBounds) => Err(unexpected(bytes, start))
}

## Parse `"key": value` pairs up to the closing brace. `start` is at the first key.
parse_members : List(U8), U64, List((Str, JsonValue)) -> Try(Parsed, [InvalidJson(Str)])
parse_members = |bytes, start, members| {
	key_start = skip_whitespace(bytes, start)
	if bytes.get(key_start) != Ok('"') {
		return Err(unexpected(bytes, key_start))
	}
	key = parse_string(bytes, key_start + 1)?

	colon = skip_whitespace(bytes, key.next)
	if bytes.get(colon) != Ok(':') {
		return Err(unexpected(bytes, colon))
	}
	member = parse_value(bytes, skip_whitespace(bytes, colon + 1))?

	collected = members.append((key.text, member.value))
	separator = skip_whitespace(bytes, member.next)
	match bytes.get(separator) {
		Ok(',') => parse_members(bytes, separator + 1, collected)
		Ok('}') => Ok({ value: Object(collected), next: separator + 1 })
		_ => Err(unexpected(bytes, separator))
	}
}

## Parse comma-separated values up to the closing bracket. `start` is at the first value.
parse_elements : List(U8), U64, List(JsonValue) -> Try(Parsed, [InvalidJson(Str)])
parse_elements = |bytes, start, elements| {
	element = parse_value(bytes, skip_whitespace(bytes, start))?
	collected = elements.append(element.value)
	separator = skip_whitespace(bytes, element.next)

	match bytes.get(separator) {
		Ok(',') => parse_elements(bytes, separator + 1, collected)
		Ok(']') => Ok({ value: Array(collected), next: separator + 1 })
		_ => Err(unexpected(bytes, separator))
	}
}

parse_literal : List(U8), U64, Str, JsonValue -> Try(Parsed, [InvalidJson(Str)])
parse_literal = |bytes, start, word, value| {
	expected = word.to_utf8()
	if bytes.sublist({ start, len: expected.len() }) == expected {
		Ok({ value, next: start + expected.len() })
	} else {
		Err(unexpected(bytes, start))
	}
}

## Parse the rest of a string. `start` is just after the opening quote.
parse_string : List(U8), U64 -> Try({ text : Str, next : U64 }, [InvalidJson(Str)])
parse_string = |bytes, start| {
	var $content = []
	var $index = start

	while $index < bytes.len() {
		byte = bytes.get($index) ?? 0
		if byte == '"' {
			text = Str.from_utf8($content) ? |_| InvalidJson("string is not valid UTF-8")
			return Ok({ text, next: $index + 1 })
		} else if byte == '\\' {
			escape = parse_escape(bytes, $index + 1)?
			$content = $content.concat(escape.bytes)
			$index = escape.next
		} else {
			$content = $content.append(byte)
			$index = $index + 1
		}
	}

	Err(InvalidJson("unterminated string"))
}

## Parse one escape sequence. `index` is just after the backslash.
parse_escape : List(U8), U64 -> Try({ bytes : List(U8), next : U64 }, [InvalidJson(Str)])
parse_escape = |bytes, index| {
	single = |byte| Ok({ bytes: [byte], next: index + 1 })

	match bytes.get(index) {
		Ok('"') => single('"')
		Ok('\\') => single('\\')
		Ok('/') => single('/')
		Ok('b') => single(0x08)
		Ok('f') => single(0x0C)
		Ok('n') => single('\n')
		Ok('r') => single('\r')
		Ok('t') => single('\t')
		Ok('u') => parse_unicode_escape(bytes, index + 1)
		_ => Err(unexpected(bytes, index))
	}
}

## Parse the four hex digits of a unicode escape, joining a surrogate pair into one character.
parse_unicode_escape : List(U8), U64 -> Try({ bytes : List(U8), next : U64 }, [InvalidJson(Str)])
parse_unicode_escape = |bytes, index| {
	first = hex4(bytes, index)?
	has_second = bytes.sublist({ start: index + 4, len: 2 }) == ['\\', 'u']
	second = if has_second { hex4(bytes, index + 6) ?? 0 } else { 0 }
	is_high_surrogate = first >= 0xD800 and first < 0xDC00
	is_low_surrogate = second >= 0xDC00 and second < 0xE000

	if is_high_surrogate and is_low_surrogate {
		code_point = 0x1_0000 + (first - 0xD800) * 0x400 + (second - 0xDC00)
		Ok({ bytes: Utf8.encode(code_point), next: index + 10 })
	} else if first >= 0xD800 and first < 0xE000 {
		# A lone surrogate is not a character; substitute U+FFFD like most decoders.
		Ok({ bytes: Utf8.encode(0xFFFD), next: index + 4 })
	} else {
		Ok({ bytes: Utf8.encode(first), next: index + 4 })
	}
}

hex4 : List(U8), U64 -> Try(U32, [InvalidJson(Str)])
hex4 = |bytes, index| {
	digits = Str.from_utf8_lossy(bytes.sublist({ start: index, len: 4 }))
	match Hex.decode(digits) {
		Ok([high, low]) => Ok(high.to_u32() * 256 + low.to_u32())
		_ => Err(InvalidJson("invalid unicode escape at byte ${index.to_str()}"))
	}
}

## Parse `-?digits(.digits)?([eE][+-]?digits)?` and keep the text as written.
parse_number : List(U8), U64 -> Try(Parsed, [InvalidJson(Str)])
parse_number = |bytes, start| {
	digits_start = if bytes.get(start) == Ok('-') { start + 1 } else { start }
	integer_end = skip_digits(bytes, digits_start)
	fraction_end = if bytes.get(integer_end) == Ok('.') { skip_digits(bytes, integer_end + 1) } else { integer_end }
	end = skip_exponent(bytes, fraction_end)
	has_integer_digits = integer_end > digits_start
	has_leading_zero = integer_end > digits_start + 1 and bytes.get(digits_start) == Ok('0')
	has_empty_fraction = fraction_end == integer_end + 1

	if has_integer_digits and !has_leading_zero and !has_empty_fraction {
		lexeme = Str.from_utf8_lossy(bytes.sublist({ start, len: end - start }))
		Ok({ value: Number(lexeme), next: end })
	} else {
		Err(unexpected(bytes, start))
	}
}

## The index after an exponent starting at `start`, or `start` itself if there is none.
skip_exponent : List(U8), U64 -> U64
skip_exponent = |bytes, start| match bytes.get(start) {
	Ok('e') | Ok('E') => {
		digits_start = match bytes.get(start + 1) {
			Ok('+') | Ok('-') => start + 2
			_ => start + 1
		}
		digits_end = skip_digits(bytes, digits_start)
		if digits_end > digits_start { digits_end } else { start }
	}
	_ => start
}

skip_digits : List(U8), U64 -> U64
skip_digits = |bytes, start| {
	var $index = start
	while Ascii.is_digit(bytes.get($index) ?? 0) {
		$index = $index + 1
	}
	$index
}

skip_whitespace : List(U8), U64 -> U64
skip_whitespace = |bytes, start| {
	var $index = start
	while is_json_whitespace(bytes.get($index) ?? 0) {
		$index = $index + 1
	}
	$index
}

is_json_whitespace : U8 -> Bool
is_json_whitespace = |byte| match byte {
	' ' | '\t' | '\n' | '\r' => True
	_ => False
}

unexpected : List(U8), U64 -> [InvalidJson(Str)]
unexpected = |bytes, index| match bytes.get(index) {
	Ok(byte) => InvalidJson("unexpected '${Str.from_utf8_lossy([byte])}' at byte ${index.to_str()}")
	Err(OutOfBounds) => InvalidJson("unexpected end of input")
}

# Tests

## Parse and re-print compactly, so tests can compare plain strings.
reprint : Str -> Try(Str, [InvalidJson(Str)])
reprint = |text| JsonValue.parse(text).map_ok(JsonValue.to_compact)

expect reprint(" { \"a\" : [1, 2.5, -3e2, {\"b\": null}], \"c\": true } ") == Ok("{\"a\":[1,2.5,-3e2,{\"b\":null}],\"c\":true}")
expect reprint("\"tab\\there \\u00e9 \\ud83d\\udd25\"") == Ok("\"tab\\there é 🔥\"")
expect reprint("[]") == Ok("[]")
expect reprint("{\"b\":1,\"a\":2}") == Ok("{\"b\":1,\"a\":2}")
expect reprint("") == Err(InvalidJson("unexpected end of input"))
expect reprint("{\"a\":1,}") == Err(InvalidJson("unexpected '}' at byte 7"))
expect reprint("[1 2]") == Err(InvalidJson("unexpected '2' at byte 3"))
expect reprint("1.") == Err(InvalidJson("unexpected '1' at byte 0"))
expect reprint("007") == Err(InvalidJson("unexpected '0' at byte 0"))
expect reprint("true false") == Err(InvalidJson("trailing characters at byte 5"))
expect reprint("\"open") == Err(InvalidJson("unterminated string"))

expect JsonValue.parse("{\"a\":{\"b\":[1,{}]},\"c\":[]}").map_ok(JsonValue.to_pretty)
	== Ok("{\n  \"a\": {\n    \"b\": [\n      1,\n      {}\n    ]\n  },\n  \"c\": []\n}")

expect {
	document = JsonValue.parse("{\"exp\": 1700000000, \"name\": \"ms\"}")?
	exp = document.get("exp")?
	name = document.get("name")?
	exp.to_i64() == Ok(1_700_000_000) and name.to_i64() == Err(NotAnInteger)
}
