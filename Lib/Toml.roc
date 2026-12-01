import Ascii
import JsonValue
import Text

## A practical subset of TOML, enough to convert configuration files.
##
## Supported: `key = value` pairs with bare, quoted and dotted keys, `[table]`
## and `[[array of tables]]` headers, basic and literal strings, numbers,
## booleans, arrays (also spanning lines) and inline tables. Dates and times
## are kept as strings. Multi-line strings are not supported.
Toml :: [].{
	## Fails for documents TOML cannot express: a top level that is not a table, or a null.
	to_str : JsonValue -> Try(Str, [UnsupportedToml(Str)])
	to_str = |value| match value {
		Object(members) => {
			lines = table_lines([], members)?
			# A document that opens with a table header has no blank line above it.
			body = match lines {
				["", .. as rest] => rest
				_ => lines
			}

			Ok(Str.join_with(body, "\n"))
		}
		_ => Err(UnsupportedToml("the top level of a TOML document must be a table"))
	}

	parse : Str -> Try(JsonValue, [InvalidToml(Str)])
	parse = |text| {
		var $root = empty_table
		var $table = []

		for line in logical_lines(text) {
			match line {
				"[[${name}]]" => {
					$table = key_path(name)
					$root = modify($root, $table, append_table)
				}
				"[${name}]" => {
					$table = key_path(name)
					$root = modify($root, $table, keep_or_create_table)
				}
				_ => {
					{ before: key, after: raw_value } = line.split_first("=") ? |_| InvalidToml("expected 'key = value' but found: ${line}")
					if !is_key(key) {
						return Err(InvalidToml("invalid key: ${key.trim()}"))
					}
					value = parse_value(raw_value.trim())?
					$root = modify($root, $table.concat(key_path(key)), |_| value)
				}
			}
		}

		Ok($root)
	}
}

empty_table : JsonValue
empty_table = Object([])

# Printing

## The lines of a table: its own values first, then its sub-tables under their headers.
table_lines : List(Str), List((Str, JsonValue)) -> Try(List(Str), [UnsupportedToml(Str)])
table_lines = |path, members| {
	var $values = []
	var $tables = []

	for entry in members {
		(key, member) = entry
		member_path = path.append(key_text(key))
		header = Str.join_with(member_path, ".")

		match member {
			Object(sub_members) => {
				sub_lines = table_lines(member_path, sub_members)?
				$tables = $tables.concat(["", "[${header}]"]).concat(sub_lines)
			}
			Array(items) if !items.is_empty() and items.all(is_table) => {
				for item in items {
					item_lines = table_lines(member_path, members_of(item))?
					$tables = $tables.concat(["", "[[${header}]]"]).concat(item_lines)
				}
			}
			_ => {
				text = inline_text(member)?
				$values = $values.append("${key_text(key)} = ${text}")
			}
		}
	}

	Ok($values.concat($tables))
}

inline_text : JsonValue -> Try(Str, [UnsupportedToml(Str)])
inline_text = |value| match value {
	Null => Err(UnsupportedToml("TOML has no null value"))
	Boolean(flag) => if flag { Ok("true") } else { Ok("false") }
	Number(lexeme) => Ok(lexeme)
	String(text) => Ok(JsonValue.quote(text))
	Array(items) => {
		parts = items.map_try(inline_text)?
		Ok("[${Str.join_with(parts, ", ")}]")
	}
	Object(members) => {
		parts = members.map_try(|(key, member)| inline_text(member).map_ok(|text| "${key_text(key)} = ${text}"))?
		Ok("{ ${Str.join_with(parts, ", ")} }")
	}
}

## A key written bare when it only uses letters, digits, `_` and `-`, otherwise quoted.
key_text : Str -> Str
key_text = |key| {
	is_bare = !key.is_empty() and key.to_utf8().all(|byte| Ascii.is_alphanumeric(byte) or byte == '_' or byte == '-')
	if is_bare { key } else { JsonValue.quote(key) }
}

is_table : JsonValue -> Bool
is_table = |value| match value {
	Object(_) => True
	_ => False
}

members_of : JsonValue -> List((Str, JsonValue))
members_of = |value| match value {
	Object(members) => members
	_ => []
}

# Parsing: lines

apostrophe : U8
apostrophe = 0x27

## The meaningful lines: comments and blank lines removed, and arrays that
## span several lines joined into one.
logical_lines : Str -> List(Str)
logical_lines = |text| {
	var $lines = []
	var $unfinished = ""

	for raw in Text.lines(text) {
		line = strip_comment(raw).trim()
		joined = if $unfinished.is_empty() { line } else { "${$unfinished} ${line}" }

		if has_open_bracket(joined) {
			$unfinished = joined
		} else {
			$unfinished = ""
			if !joined.is_empty() {
				$lines = $lines.append(joined)
			}
		}
	}

	$lines
}

strip_comment : Str -> Str
strip_comment = |line| {
	bytes = line.to_utf8()

	match mask_strings(bytes).find_first_index(|byte| byte == '#') {
		Ok(index) => Str.from_utf8_lossy(bytes.take_first(index))
		Err(NotFound) => line
	}
}

has_open_bracket : Str -> Bool
has_open_bracket = |line| {
	structure = mask_strings(line.to_utf8())
	opened = structure.count_if(|byte| byte == '[' or byte == '{')
	closed = structure.count_if(|byte| byte == ']' or byte == '}')

	opened > closed
}

## Blank out string literals, quotes included, so that structural characters
## like `#` and `,` can be found with a plain scan.
mask_strings : List(U8) -> List(U8)
mask_strings = |bytes| {
	var $masked = []
	var $quote = 0
	var $is_escaped = False

	for byte in bytes {
		if $quote == 0 {
			is_opening = byte == '"' or byte == apostrophe
			$quote = if is_opening { byte } else { 0 }
			$masked = $masked.append(if (is_opening) ' ' else byte)
		} else {
			is_closing = byte == $quote and !$is_escaped
			# Backslash escapes only exist in double-quoted strings.
			$is_escaped = $quote == '"' and byte == '\\' and !$is_escaped
			$quote = if is_closing { 0 } else { $quote }
			$masked = $masked.append(' ')
		}
	}

	$masked
}

## Split at commas that are outside strings, arrays and inline tables.
split_top_level : Str -> List(Str)
split_top_level = |text| {
	bytes = text.to_utf8()
	structure = mask_strings(bytes)
	var $parts = []
	var $depth = 0.I64
	var $part_start = 0
	var $index = 0

	for byte in structure {
		if byte == '[' or byte == '{' {
			$depth = $depth + 1
		} else if byte == ']' or byte == '}' {
			$depth = $depth - 1
		} else if byte == ',' and $depth == 0 {
			$parts = $parts.append(bytes.sublist({ start: $part_start, len: $index - $part_start }))
			$part_start = $index + 1
		}
		$index = $index + 1
	}

	$parts
		.append(bytes.drop_first($part_start))
		.map(|part| Str.from_utf8_lossy(part).trim())
		.drop_if(|part| part.is_empty())
}

# Parsing: values

parse_value : Str -> Try(JsonValue, [InvalidToml(Str)])
parse_value = |text| {
	if text.starts_with("\"") {
		# A basic string uses the same escapes as a JSON string.
		JsonValue.parse(text).map_err(|_| InvalidToml("invalid string: ${text}"))
	} else if text.starts_with("'") and text.ends_with("'") and text.count_utf8_bytes() >= 2 {
		Ok(String(text.drop_prefix("'").drop_suffix("'")))
	} else if text.starts_with("[") and text.ends_with("]") {
		items = split_top_level(text.drop_prefix("[").drop_suffix("]")).map_try(parse_value)?
		Ok(Array(items))
	} else if text.starts_with("{") and text.ends_with("}") {
		members = split_top_level(text.drop_prefix("{").drop_suffix("}")).map_try(parse_inline_member)?
		Ok(Object(members))
	} else {
		parse_bare(text)
	}
}

parse_inline_member : Str -> Try((Str, JsonValue), [InvalidToml(Str)])
parse_inline_member = |text| {
	{ before: key, after: raw_value } = text.split_first("=") ? |_| InvalidToml("expected 'key = value' but found: ${text}")
	value = parse_value(raw_value.trim())?

	Ok((unquote(key.trim()), value))
}

## Booleans, numbers, and dates (which are kept as strings).
parse_bare : Str -> Try(JsonValue, [InvalidToml(Str)])
parse_bare = |text| match text {
	"true" => Ok(Boolean(True))
	"false" => Ok(Boolean(False))
	_ => {
		number = text.replace_each("_", "").drop_prefix("+")
		starts_with_digit = Ascii.is_digit(text.to_utf8().first() ?? 0)

		match JsonValue.parse(number) {
			Ok(Number(lexeme)) => Ok(Number(lexeme))
			_ => if starts_with_digit { Ok(String(text)) } else { Err(InvalidToml("unsupported value: ${text}")) }
		}
	}
}

## Whether every segment of a possibly dotted key is a bare or quoted key.
is_key : Str -> Bool
is_key = |text| text.split_on(".").all(
	|segment| {
		key = segment.trim()
		key.starts_with("\"") or key.starts_with("'") or key_text(key) == key
	},
)

## The segments of a possibly dotted key, such as `server.port`.
key_path : Str -> List(Str)
key_path = |text| text.split_on(".").map(|segment| unquote(segment.trim()))

unquote : Str -> Str
unquote = |key| {
	is_quoted = key.count_utf8_bytes() >= 2 and ((key.starts_with("\"") and key.ends_with("\"")) or (key.starts_with("'") and key.ends_with("'")))

	if is_quoted {
		Str.from_utf8_lossy(key.to_utf8().drop_first(1).drop_last(1))
	} else {
		key
	}
}

# Parsing: building the document

## Replace the value at `path` with `change` applied to what is there now,
## creating the tables on the way. When the path runs through an array of
## tables, it continues in the array's last table.
modify : JsonValue, List(Str), (Try(JsonValue, [Missing]) -> JsonValue) -> JsonValue
modify = |node, path, change| match path {
	[] => node
	[key, .. as rest] => {
		members = members_of(node)
		current = find_member(members, key)
		updated : JsonValue
		updated = if rest.is_empty() {
			change(current)
		} else {
			match current {
				Ok(Array(tables)) => Array(tables.drop_last(1).append(modify(tables.last() ?? empty_table, rest, change)))
				Ok(child) => modify(child, rest, change)
				Err(Missing) => modify(empty_table, rest, change)
			}
		}

		Object(put_member(members, key, updated))
	}
}

## `[[name]]` starts a new table at the end of the array called `name`.
append_table : Try(JsonValue, [Missing]) -> JsonValue
append_table = |current| match current {
	Ok(Array(tables)) => Array(tables.append(empty_table))
	_ => Array([empty_table])
}

## `[name]` switches to the table called `name`, which may already have values.
keep_or_create_table : Try(JsonValue, [Missing]) -> JsonValue
keep_or_create_table = |current| match current {
	Ok(existing) => existing
	Err(Missing) => empty_table
}

find_member : List((Str, JsonValue)), Str -> Try(JsonValue, [Missing])
find_member = |members, key| match members.find_first(|(name, _)| name == key) {
	Ok((_, member)) => Ok(member)
	Err(NotFound) => Err(Missing)
}

put_member : List((Str, JsonValue)), Str, JsonValue -> List((Str, JsonValue))
put_member = |members, key, value| {
	if members.any(|(name, _)| name == key) {
		members.map(|(name, member)| if name == key { (name, value) } else { (name, member) })
	} else {
		members.append((key, value))
	}
}

# Tests

## Convert TOML to compact JSON, so tests can compare plain strings.
to_json : Str -> Try(Str, [InvalidToml(Str)])
to_json = |text| Toml.parse(text).map_ok(JsonValue.to_compact)

expect to_json("name = \"ms\" # the tool\nversion = 2\nstable = true") == Ok("{\"name\":\"ms\",\"version\":2,\"stable\":true}")
expect to_json("[package]\nname = 'ms'\n\n[package.meta]\nsize = 1_000") == Ok("{\"package\":{\"name\":\"ms\",\"meta\":{\"size\":1000}}}")
expect to_json("tags = [\n  \"a, b\",\n  \"c\", # last\n]\npoint = { x = 1, y = [2, 3] }") == Ok("{\"tags\":[\"a, b\",\"c\"],\"point\":{\"x\":1,\"y\":[2,3]}}")
expect to_json("[[bin]]\nname = \"a\"\n\n[[bin]]\nname = \"b\"\n[bin.opts]\nfast = true") == Ok("{\"bin\":[{\"name\":\"a\"},{\"name\":\"b\",\"opts\":{\"fast\":true}}]}")
expect to_json("server.port = 8080\nbuilt = 2026-11-30") == Ok("{\"server\":{\"port\":8080},\"built\":\"2026-11-30\"}")
expect to_json("name: ms") == Err(InvalidToml("expected 'key = value' but found: name: ms"))
expect to_json("key = nope") == Err(InvalidToml("unsupported value: nope"))
expect to_json("cmd: a = 1") == Err(InvalidToml("invalid key: cmd: a"))

expect {
	document = JsonValue.parse("{\"name\":\"ms\",\"tags\":[\"a\",1],\"package\":{\"version\":\"0.2.0\",\"meta\":{\"ok\":true}},\"bin\":[{\"name\":\"a\"},{\"name\":\"b\"}]}")?

	Toml.to_str(document)
		== Ok("name = \"ms\"\ntags = [\"a\", 1]\n\n[package]\nversion = \"0.2.0\"\n\n[package.meta]\nok = true\n\n[[bin]]\nname = \"a\"\n\n[[bin]]\nname = \"b\"")
}

expect JsonValue.parse("{\"a\":null}").map_ok(Toml.to_str) == Ok(Err(UnsupportedToml("TOML has no null value")))
expect Toml.to_str(Array([])) == Err(UnsupportedToml("the top level of a TOML document must be a table"))
