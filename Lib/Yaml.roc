import JsonValue
import Text

## A practical subset of YAML, enough to convert configuration files.
##
## Supported: block mappings and sequences nested by indentation, plain and
## quoted scalars, comments, and flow collections that are also valid JSON
## (like `[1, 2]`). Not supported: anchors, tags, multi-document streams and
## block scalars (`|` and `>`).
Yaml :: [].{
	to_str : JsonValue -> Str
	to_str = |value| Str.join_with(block_lines(value, 0), "\n")

	parse : Str -> Try(JsonValue, [InvalidYaml(Str)])
	parse = |text| {
		lines = Text.lines(text).keep_oks(to_line)
		parsed = parse_block(lines, 0)?

		match lines.get(parsed.next) {
			Ok(extra) => Err(InvalidYaml("unexpected content: ${extra.content}"))
			Err(OutOfBounds) => Ok(parsed.value)
		}
	}
}

# Printing

## The lines of `value` written as a block at the given nesting depth.
block_lines : JsonValue, U64 -> List(Str)
block_lines = |value, depth| {
	indent = "  ".repeat(depth)

	match value {
		Object(members) if !members.is_empty() => members.join_map(|(key, member)| member_lines(key, member, depth))
		Array(items) if !items.is_empty() => items.join_map(|item| item_lines(item, depth))
		_ => ["${indent}${scalar_text(value)}"]
	}
}

member_lines : Str, JsonValue, U64 -> List(Str)
member_lines = |key, member, depth| {
	head = "${"  ".repeat(depth)}${string_text(key)}:"

	match member {
		Object(members) if !members.is_empty() => block_lines(member, depth + 1).prepend(head)
		# A sequence under a key sits at the key's own indentation.
		Array(items) if !items.is_empty() => block_lines(member, depth).prepend(head)
		_ => ["${head} ${scalar_text(member)}"]
	}
}

item_lines : JsonValue, U64 -> List(Str)
item_lines = |item, depth| {
	indent = "  ".repeat(depth)

	# A nested block starts on the dash's own line, so its first line swaps
	# its indentation for the dash.
	match block_lines(item, depth + 1) {
		[first, .. as rest] => rest.prepend("${indent}- ${first.trim_start()}")
		[] => []
	}
}

scalar_text : JsonValue -> Str
scalar_text = |value| match value {
	Null => "null"
	Boolean(flag) => if (flag) "true" else "false"
	Number(lexeme) => lexeme
	String(text) => string_text(text)
	Array(_) => "[]"
	Object(_) => "{}"
}

## A string as a plain scalar where that reads back unchanged, otherwise double-quoted.
string_text : Str -> Str
string_text = |text| {
	reads_back = match plain_scalar(text) {
		String(parsed) => parsed == text
		_ => False
	}
	has_syntax = [": ", " #", "\n", "\""].any(|marker| text.contains(marker))
	has_special_start = ["-", "?", "[", "]", "{", "}", "#", "&", "*", "!", "|", ">", "'", "%", "@", "`", " "].any(|start| text.starts_with(start))
	has_special_end = text.ends_with(":") or text.ends_with(" ")

	if reads_back and !has_syntax and !has_special_start and !has_special_end {
		text
	} else {
		JsonValue.quote(text)
	}
}

# Parsing
#
# The text is reduced to its meaningful lines, each with its indentation.
# Every parser takes those lines and the index to start at, and returns the
# value it read together with the index of the first line after it.

Line : { indent : U64, content : Str }

Parsed : { value : JsonValue, next : U64 }

to_line : Str -> Try(Line, [Skipped])
to_line = |raw| {
	content = raw.trim()

	if content.is_empty() or content.starts_with("#") or content == "---" {
		Err(Skipped)
	} else {
		Ok({ indent: raw.count_utf8_bytes() - raw.trim_start().count_utf8_bytes(), content })
	}
}

## Parse the block that starts at line `start`; that line's indentation is the block's.
parse_block : List(Line), U64 -> Try(Parsed, [InvalidYaml(Str)])
parse_block = |lines, start| match lines.get(start) {
	Err(OutOfBounds) => Ok({ value: Null, next: start })
	Ok(line) =>
		if is_sequence_item(line.content) {
			parse_sequence(lines, start, line.indent, [])
		} else if split_key(line.content).is_ok() {
			parse_mapping(lines, start, line.indent, [])
		} else {
			value = scalar_value(line.content)?
			Ok({ value, next: start + 1 })
		}
}

parse_sequence : List(Line), U64, U64, List(JsonValue) -> Try(Parsed, [InvalidYaml(Str)])
parse_sequence = |lines, index, indent, items| match lines.get(index) {
	Ok(line) if line.indent == indent and is_sequence_item(line.content) => {
		rest = line.content.drop_prefix("-").trim_start()
		item = if rest.is_empty() {
			parse_child(lines, index + 1, indent)?
		} else {
			# Whatever follows the dash starts a block of its own, indented past
			# the dash. Re-read this line as the first line of that block.
			dash_width = line.content.count_utf8_bytes() - rest.count_utf8_bytes()
			inline = lines.set(index, { indent: indent + dash_width, content: rest }) ?? lines
			parse_block(inline, index)?
		}

		parse_sequence(lines, item.next, indent, items.append(item.value))
	}
	_ => Ok({ value: Array(items), next: index })
}

parse_mapping : List(Line), U64, U64, List((Str, JsonValue)) -> Try(Parsed, [InvalidYaml(Str)])
parse_mapping = |lines, index, indent, members| match lines.get(index) {
	Ok(line) if line.indent == indent => {
		{ key, rest } = split_key(line.content) ? |_| InvalidYaml("expected 'key: value' but found: ${line.content}")
		member = if rest.is_empty() {
			parse_child(lines, index + 1, indent)?
		} else {
			value = scalar_value(rest)?
			{ value, next: index + 1 }
		}

		parse_mapping(lines, member.next, indent, members.append((key, member.value)))
	}
	Ok(line) if line.indent > indent => Err(InvalidYaml("unexpected indentation: ${line.content}"))
	_ => Ok({ value: Object(members), next: index })
}

## The value of a key or dash with nothing after it: the more indented block
## that follows, a sequence at the same indentation, or null.
parse_child : List(Line), U64, U64 -> Try(Parsed, [InvalidYaml(Str)])
parse_child = |lines, index, parent_indent| match lines.get(index) {
	Ok(line) if line.indent > parent_indent or (line.indent == parent_indent and is_sequence_item(line.content)) =>
		parse_block(lines, index)
	_ => Ok({ value: Null, next: index })
}

is_sequence_item : Str -> Bool
is_sequence_item = |content| content == "-" or content.starts_with("- ")

## Split `key: value` or `key:`. Quoted keys are supported, escaped quotes inside them are not.
split_key : Str -> Try({ key : Str, rest : Str }, [NotAKey])
split_key = |content| {
	if content.starts_with("[") or content.starts_with("{") {
		Err(NotAKey)
	} else if content.starts_with("\"") {
		split_quoted_key(content, "\"")
	} else if content.starts_with("'") {
		split_quoted_key(content, "'")
	} else {
		match content.split_first(": ") {
			Ok({ before, after }) => Ok({ key: before.trim_end(), rest: after.trim() })
			Err(NotFound) =>
				if content.ends_with(":") {
					Ok({ key: content.drop_suffix(":").trim_end(), rest: "" })
				} else {
					Err(NotAKey)
				}
		}
	}
}

split_quoted_key : Str, Str -> Try({ key : Str, rest : Str }, [NotAKey])
split_quoted_key = |content, quote| {
	{ before: key, after } = content.drop_prefix(quote).split_first(quote) ? |_| NotAKey

	if after == ":" {
		Ok({ key, rest: "" })
	} else if after.starts_with(": ") {
		Ok({ key, rest: after.drop_prefix(": ").trim() })
	} else {
		Err(NotAKey)
	}
}

scalar_value : Str -> Try(JsonValue, [InvalidYaml(Str)])
scalar_value = |raw| {
	text = raw.trim()

	if text.starts_with("\"") {
		JsonValue.parse(text).map_err(|_| InvalidYaml("invalid double-quoted string: ${text}"))
	} else if text.starts_with("'") {
		if text.ends_with("'") and text.count_utf8_bytes() >= 2 {
			Ok(String(text.drop_prefix("'").drop_suffix("'").replace_each("''", "'")))
		} else {
			Err(InvalidYaml("unterminated single-quoted string: ${text}"))
		}
	} else if text.starts_with("[") or text.starts_with("{") {
		JsonValue.parse(text).map_err(|_| InvalidYaml("unsupported flow collection: ${text}"))
	} else {
		Ok(plain_scalar(strip_comment(text)))
	}
}

strip_comment : Str -> Str
strip_comment = |text| match text.split_first(" #") {
	Ok({ before, .. }) => before.trim_end()
	Err(NotFound) => text
}

## Resolve an unquoted scalar the way YAML's core schema does.
plain_scalar : Str -> JsonValue
plain_scalar = |text| match text {
	"" | "~" | "null" | "Null" | "NULL" => Null
	"true" | "True" | "TRUE" => Boolean(True)
	"false" | "False" | "FALSE" => Boolean(False)
	_ => match JsonValue.parse(text) {
		Ok(Number(lexeme)) => Number(lexeme)
		_ => String(text)
	}
}

# Tests

## Convert YAML to compact JSON, so tests can compare plain strings.
to_json : Str -> Try(Str, [InvalidYaml(Str)])
to_json = |text| Yaml.parse(text).map_ok(JsonValue.to_compact)

expect to_json("name: ms\nversion: 2\nstable: true\nnotes: ~") == Ok("{\"name\":\"ms\",\"version\":2,\"stable\":true,\"notes\":null}")
expect to_json("# tools\ntools:\n  - hash\n  - uuid\nmeta:\n  lang: roc # comment\n") == Ok("{\"tools\":[\"hash\",\"uuid\"],\"meta\":{\"lang\":\"roc\"}}")
expect to_json("list:\n- a\n- b\nafter: 1") == Ok("{\"list\":[\"a\",\"b\"],\"after\":1}")
expect to_json("- name: a\n  size: 1\n- name: b\n  size: 2") == Ok("[{\"name\":\"a\",\"size\":1},{\"name\":\"b\",\"size\":2}]")
expect to_json("- - 1\n  - 2\n- []") == Ok("[[1,2],[]]")
expect to_json("quoted: \"a: b\"\nsingle: 'it''s'\nurl: http://x.dev:80") == Ok("{\"quoted\":\"a: b\",\"single\":\"it's\",\"url\":\"http://x.dev:80\"}")
expect to_json("just a sentence") == Ok("\"just a sentence\"")
expect to_json("a: 1\n    b: 2") == Err(InvalidYaml("unexpected indentation: b: 2"))

expect {
	document = JsonValue.parse("{\"name\":\"ms\",\"tags\":[\"a\",\"1\"],\"nested\":{\"on\":true,\"list\":[{\"k\":null}]},\"empty\":[]}")?

	Yaml.to_str(document) == "name: ms\ntags:\n- a\n- \"1\"\nnested:\n  on: true\n  list:\n  - k: null\nempty: []"
}
