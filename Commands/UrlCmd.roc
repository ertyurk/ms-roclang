import pf.Stdout
import ../Cli/Input as Input
import ../Lib/Ascii as Ascii
import ../Lib/Hex as Hex
import ../Lib/JsonValue as JsonValue

## `ms url`
UrlCmd :: [].{
	summary : Str
	summary = "URL encode, decode, or parse"

	usage : Str
	usage = "ms url <encode|decode|parse> [TEXT]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		["encode", .. as rest] => {
			text = Input.required_text!(rest, "No text provided")?
			Stdout.line!(encode(text))
		}
		["decode", .. as rest] => {
			text = Input.required_text!(rest, "No text provided")?
			decoded = decode(text)?
			Stdout.line!(decoded)
		}
		["parse", .. as rest] => {
			url = Input.required_text!(rest, "No URL provided")?
			parsed = parse(url)?
			Stdout.line!(parsed.to_pretty())
		}
		_ => Err(Usage(usage))
	}

	## Form-style percent encoding: unreserved characters stay, a space becomes
	## `+`, and every other byte becomes `%XX`.
	encode : Str -> Str
	encode = |text| Str.join_with(text.to_utf8().map(encode_byte), "")

	## The reverse of `encode`. Malformed escapes are errors.
	decode : Str -> Try(Str, [InvalidInput(Str)])
	decode = |text| {
		bytes = decode_strict(text.to_utf8(), [])?
		Str.from_utf8(bytes).map_err(|_| InvalidInput("Invalid UTF-8 sequence in decoded data"))
	}

	## Split a URL into `protocol`, `domain`, `path` and `query`, where the
	## query is an object with typed values. Parts a URL does not have are
	## empty strings. Accepts partial URLs: `example.com/a`, `/a?b=1`, `?b=1`.
	parse : Str -> Try(JsonValue, [InvalidInput(Str)])
	parse = |url| {
		if url.is_empty() {
			return Err(InvalidInput("URL cannot be empty"))
		}

		{ protocol, domain, path, query } = split(url)

		Ok(Object([("protocol", String(protocol)), ("domain", String(domain)), ("path", String(path)), ("query", parse_query(query))]))
	}
}

# Encoding

encode_byte : U8 -> Str
encode_byte = |byte| {
	if Ascii.is_alphanumeric(byte) or byte == '-' or byte == '_' or byte == '.' or byte == '~' {
		Str.from_utf8_lossy([byte])
	} else if byte == ' ' {
		"+"
	} else {
		"%${Hex.encode([byte]).with_ascii_uppercased()}"
	}
}

decode_strict : List(U8), List(U8) -> Try(List(U8), [InvalidInput(Str)])
decode_strict = |remaining, decoded| match remaining {
	[] => Ok(decoded)
	['+', .. as rest] => decode_strict(rest, decoded.append(' '))
	['%', high, low, .. as rest] => {
		byte = Hex.decode_byte(high, low) ? |_| InvalidInput("Invalid hex digits in percent encoding: ${Str.from_utf8_lossy([high, low])}")
		decode_strict(rest, decoded.append(byte))
	}
	['%', _] => Err(InvalidInput("Incomplete percent encoding: missing second hex digit"))
	['%'] => Err(InvalidInput("Incomplete percent encoding: missing first hex digit"))
	[byte, .. as rest] => decode_strict(rest, decoded.append(byte))
}

## Decoding for query strings, which should never make parsing fail:
## malformed escapes are kept as written.
decode_lenient : Str -> Str
decode_lenient = |text| Str.from_utf8(decode_lenient_bytes(text.to_utf8(), [])) ?? text

decode_lenient_bytes : List(U8), List(U8) -> List(U8)
decode_lenient_bytes = |remaining, decoded| match remaining {
	[] => decoded
	['+', .. as rest] => decode_lenient_bytes(rest, decoded.append(' '))
	['%', high, low, .. as rest] => match Hex.decode_byte(high, low) {
		Ok(byte) => decode_lenient_bytes(rest, decoded.append(byte))
		Err(InvalidHex) => decode_lenient_bytes(rest, decoded.concat(['%', high, low]))
	}
	[byte, .. as rest] => decode_lenient_bytes(rest, decoded.append(byte))
}

# Parsing

## The parts of a URL as text. `query` is everything after the `?`.
Parts : { protocol : Str, domain : Str, path : Str, query : Str }

split : Str -> Parts
split = |url| {
	if url.starts_with("?") {
		{ protocol: "", domain: "", path: "", query: url.drop_prefix("?") }
	} else {
		match url.split_first("://") {
			Ok({ before: protocol, after: rest }) => split_from_domain(protocol, rest)
			Err(NotFound) => if is_likely_domain(url) { split_from_domain("https", url) } else { split_path(url) }
		}
	}
}

## Without a protocol, text counts as a domain when the part before the
## first slash looks like a host: `example.com/a` or `localhost:3000`.
is_likely_domain : Str -> Bool
is_likely_domain = |text| {
	host = match text.split_first("/") {
		Ok({ before, .. }) => before
		Err(NotFound) => text
	}

	!text.starts_with("/") and (host.contains(".") or host.contains(":"))
}

## Split `domain/path?query`. The path defaults to `/`.
split_from_domain : Str, Str -> Parts
split_from_domain = |protocol, rest| {
	{ domain, path_and_query } = match rest.split_first("/") {
		Ok({ before, after }) => { domain: before, path_and_query: "/${after}" }
		Err(NotFound) => match rest.split_first("?") {
			Ok({ before, after }) => { domain: before, path_and_query: "?${after}" }
			Err(NotFound) => { domain: rest, path_and_query: "/" }
		}
	}
	{ path, query } = split_query(path_and_query)

	{ protocol, domain, path: if path.is_empty() { "/" } else { path }, query }
}

## Split `path?query`, making the path absolute.
split_path : Str -> Parts
split_path = |text| {
	{ path, query } = split_query(text)
	absolute = if path.starts_with("/") { path } else { "/${path}" }

	{ protocol: "", domain: "", path: absolute, query }
}

split_query : Str -> { path : Str, query : Str }
split_query = |text| match text.split_first("?") {
	Ok({ before, after }) => { path: before, query: after }
	Err(NotFound) => { path: text, query: "" }
}

## `a=1&b=two` as a JSON object. A repeated key keeps its last value.
parse_query : Str -> JsonValue
parse_query = |query| {
	parameters = query.split_on("&").drop_if(|parameter| parameter.is_empty())
	members = parameters.fold(
		[],
		|members_so_far, parameter| {
			(key, value) = parse_parameter(parameter)
			members_so_far.drop_if(|(name, _)| name == key).append((key, value))
		},
	)

	Object(members)
}

parse_parameter : Str -> (Str, JsonValue)
parse_parameter = |parameter| match parameter.split_first("=") {
	Ok({ before, after }) => (decode_lenient(before), typed_value(decode_lenient(after)))
	Err(NotFound) => (decode_lenient(parameter), String(""))
}

## Query values are text, but numbers and booleans are more useful as such.
typed_value : Str -> JsonValue
typed_value = |text| match I64.from_str(text) {
	# Re-printing drops what JSON does not allow, like the zeros of `007`.
	Ok(integer) => Number(integer.to_str())
	Err(BadNumStr) => match JsonValue.parse(text) {
		Ok(Number(decimal)) => Number(decimal)
		_ =>
			if text.caseless_ascii_equals("true") {
				Boolean(True)
			} else if text.caseless_ascii_equals("false") {
				Boolean(False)
			} else {
				String(text)
			}
	}
}

# Tests

expect UrlCmd.encode("hello world") == "hello+world"
expect UrlCmd.encode("a&b=c") == "a%26b%3Dc"
expect UrlCmd.encode("café") == "caf%C3%A9"
expect UrlCmd.encode("safe-_.~") == "safe-_.~"
expect UrlCmd.decode("hello+world") == Ok("hello world")
expect UrlCmd.decode("caf%C3%A9") == Ok("café")
expect UrlCmd.decode("a%26b%3dc") == Ok("a&b=c")
expect UrlCmd.decode("100%") == Err(InvalidInput("Incomplete percent encoding: missing first hex digit"))
expect UrlCmd.decode("%4") == Err(InvalidInput("Incomplete percent encoding: missing second hex digit"))
expect UrlCmd.decode("%zz") == Err(InvalidInput("Invalid hex digits in percent encoding: zz"))
expect UrlCmd.decode("%ff") == Err(InvalidInput("Invalid UTF-8 sequence in decoded data"))

## Parse and print compactly, so tests can compare plain strings.
parse_compact : Str -> Try(Str, [InvalidInput(Str)])
parse_compact = |url| UrlCmd.parse(url).map_ok(JsonValue.to_compact)

expect parse_compact("https://example.com/path?a=1&b=two&c=TRUE&d") == Ok("{\"protocol\":\"https\",\"domain\":\"example.com\",\"path\":\"/path\",\"query\":{\"a\":1,\"b\":\"two\",\"c\":true,\"d\":\"\"}}")
expect parse_compact("example.com") == Ok("{\"protocol\":\"https\",\"domain\":\"example.com\",\"path\":\"/\",\"query\":{}}")
expect parse_compact("http://localhost:3000?x=%zz") == Ok("{\"protocol\":\"http\",\"domain\":\"localhost:3000\",\"path\":\"/\",\"query\":{\"x\":\"%zz\"}}")
expect parse_compact("?q=hello+world&n=1.5") == Ok("{\"protocol\":\"\",\"domain\":\"\",\"path\":\"\",\"query\":{\"q\":\"hello world\",\"n\":1.5}}")
expect parse_compact("api/users?id=007&id=8") == Ok("{\"protocol\":\"\",\"domain\":\"\",\"path\":\"/api/users\",\"query\":{\"id\":8}}")
expect parse_compact("/health") == Ok("{\"protocol\":\"\",\"domain\":\"\",\"path\":\"/health\",\"query\":{}}")
expect parse_compact("") == Err(InvalidInput("URL cannot be empty"))
