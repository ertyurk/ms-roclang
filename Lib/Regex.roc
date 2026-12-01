import Ascii
import Utf8

## A small backtracking regular expression engine.
##
## A pattern is parsed into a tree, compiled to a short program for a virtual
## machine, and run by a recursive interpreter that tries alternatives in
## order (the design from Russ Cox's "Regular Expression Matching: the
## Virtual Machine Approach").
##
## Supported syntax: literals, `.`, classes like `[a-z0-9_]` and `[^"]`, the
## escapes `\d \w \s` (and their negations) and `\b`, the anchors `^` and `$`,
## groups `(...)` and `(?:...)`, alternation with `|`, and the quantifiers
## `* + ? {n} {n,} {n,m}` with an optional lazy `?`.
##
## Matching is byte-based: classes and escapes are ASCII, while `.` and
## negated classes consume a whole UTF-8 character.
Regex :: { program : List(Instruction), group_count : U64 }.{
	Match : { start : U64, end : U64, text : Str, groups : List([Matched(Str), Unmatched]) }

	compile : Str -> Try(Regex, [InvalidPattern(Str)])
	compile = |pattern| {
		bytes = pattern.to_utf8()
		parsed = parse_alternation(bytes, { index: 0, groups: 0 })?

		if parsed.state.index < bytes.len() {
			# Only a closing parenthesis without an opening one stops the parser early.
			Err(InvalidPattern("unmatched ')' at byte ${parsed.state.index.to_str()}"))
		} else {
			Ok({ program: emit(parsed.node, 0).append(Accept), group_count: parsed.state.groups })
		}
	}

	## Every non-overlapping match, left to right. Positions are byte offsets.
	find_all : Regex, Str -> List(Match)
	find_all = |regex, text| {
		input = text.to_utf8()
		var $matches = []
		var $start = 0

		while $start <= input.len() {
			# After a failed or empty match, move on by one whole character.
			next_char = $start + Utf8.sequence_len(input.get($start) ?? 0)

			match match_at(regex, input, $start) {
				Ok(found) => {
					$matches = $matches.append(found)
					$start = if found.end > found.start { found.end } else { next_char }
				}
				Err(NoMatch) => {
					$start = next_char
				}
			}
		}

		$matches
	}
}

# Syntax tree

Node := [
	Literal(U8),
	AnyChar,
	Class(ByteClass),
	LineStart,
	LineEnd,
	WordBoundary,
	Sequence(List(Node)),
	Either(Node, Node),
	Optional(Node, Greed),
	ZeroOrMore(Node, Greed),
	Capture(U64, Node),
]

## A set of bytes given as inclusive ranges, possibly negated.
ByteClass : { negated : Bool, ranges : List((U8, U8)) }

Greed : [Greedy, Lazy]

digit_ranges : List((U8, U8))
digit_ranges = [('0', '9')]

word_ranges : List((U8, U8))
word_ranges = [('a', 'z'), ('A', 'Z'), ('0', '9'), ('_', '_')]

## Space plus the control characters from tab to carriage return.
space_ranges : List((U8, U8))
space_ranges = [(' ', ' '), ('\t', '\r')]

# Parser
#
# Recursive descent over the pattern bytes. The state is the read position
# and the number of capture groups opened so far.

ParseState : { index : U64, groups : U64 }

ParsedNode : { node : Node, state : ParseState }

## alternation := sequence ('|' alternation)?
parse_alternation : List(U8), ParseState -> Try(ParsedNode, [InvalidPattern(Str)])
parse_alternation = |pattern, state| {
	left = parse_sequence(pattern, state, [])?

	if pattern.get(left.state.index) == Ok('|') {
		after_bar = { index: left.state.index + 1, groups: left.state.groups }
		right = parse_alternation(pattern, after_bar)?
		Ok({ node: Either(left.node, right.node), state: right.state })
	} else {
		Ok(left)
	}
}

## sequence := (atom quantifier?)*
parse_sequence : List(U8), ParseState, List(Node) -> Try(ParsedNode, [InvalidPattern(Str)])
parse_sequence = |pattern, state, nodes| match pattern.get(state.index) {
	Err(OutOfBounds) | Ok('|') | Ok(')') => Ok({ node: Sequence(nodes), state })
	Ok(_) => {
		atom = parse_atom(pattern, state)?
		repeated = parse_quantifier(pattern, atom)?
		parse_sequence(pattern, repeated.state, nodes.append(repeated.node))
	}
}

parse_atom : List(U8), ParseState -> Try(ParsedNode, [InvalidPattern(Str)])
parse_atom = |pattern, state| {
	next = { index: state.index + 1, groups: state.groups }

	match pattern.get(state.index) {
		Ok('(') => parse_group(pattern, next)
		Ok('[') => parse_class(pattern, next)
		Ok('\\') => parse_escape(pattern, next)
		Ok('.') => Ok({ node: AnyChar, state: next })
		Ok('^') => Ok({ node: LineStart, state: next })
		Ok('$') => Ok({ node: LineEnd, state: next })
		Ok('*') | Ok('+') | Ok('?') => Err(InvalidPattern("nothing to repeat at byte ${state.index.to_str()}"))
		Ok(byte) => Ok({ node: Literal(byte), state: next })
		Err(OutOfBounds) => Err(InvalidPattern("unexpected end of pattern"))
	}
}

## Parse a group body. `state` is just after the opening parenthesis.
parse_group : List(U8), ParseState -> Try(ParsedNode, [InvalidPattern(Str)])
parse_group = |pattern, state| {
	is_non_capturing = pattern.sublist({ start: state.index, len: 2 }) == ['?', ':']
	group = state.groups + 1
	body_start = if is_non_capturing {
		{ index: state.index + 2, groups: state.groups }
	} else {
		{ index: state.index, groups: group }
	}
	body = parse_alternation(pattern, body_start)?

	if pattern.get(body.state.index) == Ok(')') {
		node : Node
		node = if is_non_capturing { body.node } else { Capture(group, body.node) }
		Ok({ node, state: { index: body.state.index + 1, groups: body.state.groups } })
	} else {
		Err(InvalidPattern("missing ')'"))
	}
}

## Parse an escape. `state` is just after the backslash.
parse_escape : List(U8), ParseState -> Try(ParsedNode, [InvalidPattern(Str)])
parse_escape = |pattern, state| {
	next = { index: state.index + 1, groups: state.groups }
	class = |negated, ranges| Ok({ node: Class({ negated, ranges }), state: next })
	literal = |byte| Ok({ node: Literal(byte), state: next })

	match pattern.get(state.index) {
		Ok('d') => class(False, digit_ranges)
		Ok('D') => class(True, digit_ranges)
		Ok('w') => class(False, word_ranges)
		Ok('W') => class(True, word_ranges)
		Ok('s') => class(False, space_ranges)
		Ok('S') => class(True, space_ranges)
		Ok('b') => Ok({ node: WordBoundary, state: next })
		Ok('n') => literal('\n')
		Ok('r') => literal('\r')
		Ok('t') => literal('\t')
		Ok(byte) => literal(byte)
		Err(OutOfBounds) => Err(InvalidPattern("pattern ends with a backslash"))
	}
}

## Parse a bracket class. `state` is just after the opening bracket.
parse_class : List(U8), ParseState -> Try(ParsedNode, [InvalidPattern(Str)])
parse_class = |pattern, state| {
	negated = pattern.get(state.index) == Ok('^')
	items_start = if negated { state.index + 1 } else { state.index }
	items = parse_class_items(pattern, items_start, [])?

	Ok({ node: Class({ negated, ranges: items.ranges }), state: { index: items.next, groups: state.groups } })
}

parse_class_items : List(U8), U64, List((U8, U8)) -> Try({ ranges : List((U8, U8)), next : U64 }, [InvalidPattern(Str)])
parse_class_items = |pattern, index, ranges| match pattern.get(index) {
	Err(OutOfBounds) => Err(InvalidPattern("missing ']'"))
	# A closing bracket right after the opening one is a literal.
	Ok(']') if !ranges.is_empty() => Ok({ ranges, next: index + 1 })
	Ok('\\') => {
		escaped = class_escape(pattern.get(index + 1) ?? '\\')
		parse_class_items(pattern, index + 2, ranges.concat(escaped))
	}
	Ok(low) => {
		# `a-z` is a range, unless the dash is the last character of the class.
		is_range = pattern.get(index + 1) == Ok('-') and index + 2 < pattern.len() and pattern.get(index + 2) != Ok(']')

		if is_range {
			high = pattern.get(index + 2) ?? low
			parse_class_items(pattern, index + 3, ranges.append((low, high)))
		} else {
			parse_class_items(pattern, index + 1, ranges.append((low, low)))
		}
	}
}

class_escape : U8 -> List((U8, U8))
class_escape = |byte| match byte {
	'd' => digit_ranges
	'w' => word_ranges
	's' => space_ranges
	'n' => [('\n', '\n')]
	'r' => [('\r', '\r')]
	't' => [('\t', '\t')]
	_ => [(byte, byte)]
}

Quantifier : [Once, Repeat({ min : U64, max : [AtMost(U64), Unbounded], next : U64 })]

## Wrap `atom` according to the quantifier that follows it, if any. Counted
## repetition is expanded: `a{2,4}` becomes `aaa?a?` and `a{2,}` becomes `aaa*`.
parse_quantifier : List(U8), ParsedNode -> Try(ParsedNode, [InvalidPattern(Str)])
parse_quantifier = |pattern, atom| {
	quantifier = read_quantifier(pattern, atom.state.index)?

	match quantifier {
		Once => Ok(atom)
		Repeat({ min, max, next }) => {
			is_lazy = pattern.get(next) == Ok('?')
			greed = if is_lazy { Lazy } else { Greedy }
			end = if is_lazy { next + 1 } else { next }
			required = List.repeat(atom.node, min)
			state = { index: end, groups: atom.state.groups }

			match max {
				AtMost(limit) => {
					optional : List(Node)
					optional = List.repeat(Optional(atom.node, greed), limit - min)
					Ok({ node: Sequence(required.concat(optional)), state })
				}
				Unbounded =>
					if can_match_empty(atom.node) {
						# The interpreter would loop forever on something like `(a*)*`.
						Err(InvalidPattern("cannot repeat an expression that may match nothing"))
					} else {
						Ok({ node: Sequence(required.append(ZeroOrMore(atom.node, greed))), state })
					}
			}
		}
	}
}

read_quantifier : List(U8), U64 -> Try(Quantifier, [InvalidPattern(Str)])
read_quantifier = |pattern, index| match pattern.get(index) {
	Ok('*') => Ok(Repeat({ min: 0, max: Unbounded, next: index + 1 }))
	Ok('+') => Ok(Repeat({ min: 1, max: Unbounded, next: index + 1 }))
	Ok('?') => Ok(Repeat({ min: 0, max: AtMost(1), next: index + 1 }))
	Ok('{') => read_counted(pattern, index + 1)
	_ => Ok(Once)
}

## Read `n}`, `n,}` or `n,m}`. `start` is just after the opening brace.
read_counted : List(U8), U64 -> Try(Quantifier, [InvalidPattern(Str)])
read_counted = |pattern, start| {
	body_len = pattern.drop_first(start).find_first_index(|byte| byte == '}') ? |_| InvalidPattern("missing '}'")
	body = Str.from_utf8_lossy(pattern.sublist({ start, len: body_len }))
	next = start + body_len + 1
	invalid = InvalidPattern("invalid repetition {${body}}")

	match body.split_first(",") {
		Err(NotFound) => {
			count = U64.from_str(body) ? |_| invalid
			Ok(Repeat({ min: count, max: AtMost(count), next }))
		}
		Ok({ before: min_text, after: max_text }) => {
			min = U64.from_str(min_text) ? |_| invalid

			if max_text.is_empty() {
				Ok(Repeat({ min, max: Unbounded, next }))
			} else {
				max = U64.from_str(max_text) ? |_| invalid
				if max >= min { Ok(Repeat({ min, max: AtMost(max), next })) } else { Err(invalid) }
			}
		}
	}
}

can_match_empty : Node -> Bool
can_match_empty = |node| match node {
	Literal(_) | AnyChar | Class(_) => False
	LineStart | LineEnd | WordBoundary => True
	Optional(_, _) | ZeroOrMore(_, _) => True
	Sequence(nodes) => nodes.all(can_match_empty)
	Either(left, right) => can_match_empty(left) or can_match_empty(right)
	Capture(_, inner) => can_match_empty(inner)
}

# Compiler

Instruction : [
	MatchByte(U8),
	MatchAny,
	MatchClass(ByteClass),
	AssertStart,
	AssertEnd,
	AssertWordBoundary,
	# Try the first target; if the rest of the pattern fails from there, try the second.
	Split(U64, U64),
	Jump(U64),
	# Record the current position as the start or end of a capture group.
	Save(U64),
	Accept,
]

## Compile `node` into instructions that will sit at address `base` of the program.
emit : Node, U64 -> List(Instruction)
emit = |node, base| match node {
	Literal(byte) => [MatchByte(byte)]
	AnyChar => [MatchAny]
	Class(class) => [MatchClass(class)]
	LineStart => [AssertStart]
	LineEnd => [AssertEnd]
	WordBoundary => [AssertWordBoundary]
	Sequence(nodes) => nodes.fold([], |code, item| code.concat(emit(item, base + code.len())))
	Capture(group, inner) => {
		first_slot = (group - 1) * 2
		[Save(first_slot)].concat(emit(inner, base + 1)).append(Save(first_slot + 1))
	}
	Either(left, right) => {
		left_code = emit(left, base + 1)
		right_start = base + left_code.len() + 2
		right_code = emit(right, right_start)
		end = right_start + right_code.len()

		[Split(base + 1, right_start)].concat(left_code).append(Jump(end)).concat(right_code)
	}
	Optional(inner, greed) => {
		body = emit(inner, base + 1)
		[split(greed, base + 1, base + 1 + body.len())].concat(body)
	}
	ZeroOrMore(inner, greed) => {
		body = emit(inner, base + 1)
		[split(greed, base + 1, base + body.len() + 2)].concat(body).append(Jump(base))
	}
}

## Greedy repetition prefers entering the body; lazy repetition prefers skipping it.
split : Greed, U64, U64 -> Instruction
split = |greed, body, after| match greed {
	Greedy => Split(body, after)
	Lazy => Split(after, body)
}

# Interpreter

Slot : [Unset, At(U64)]

## Run the program from instruction `pc` with the input at `position`.
run : List(Instruction), List(U8), U64, U64, List(Slot) -> Try({ end : U64, slots : List(Slot) }, [NoMatch])
run = |program, input, pc, position, slots| match program.get(pc) {
	Ok(MatchByte(expected)) =>
		if input.get(position) == Ok(expected) {
			run(program, input, pc + 1, position + 1, slots)
		} else {
			Err(NoMatch)
		}
	Ok(MatchAny) => match input.get(position) {
		Ok(byte) if byte != '\n' => run(program, input, pc + 1, position + Utf8.sequence_len(byte), slots)
		_ => Err(NoMatch)
	}
	Ok(MatchClass(class)) => match input.get(position) {
		Ok(byte) if in_class(class, byte) => run(program, input, pc + 1, position + Utf8.sequence_len(byte), slots)
		_ => Err(NoMatch)
	}
	Ok(AssertStart) => if position == 0 { run(program, input, pc + 1, position, slots) } else { Err(NoMatch) }
	Ok(AssertEnd) => if position == input.len() { run(program, input, pc + 1, position, slots) } else { Err(NoMatch) }
	Ok(AssertWordBoundary) => {
		word_before = position > 0 and is_word_byte(input.get(position - 1) ?? 0)
		word_after = is_word_byte(input.get(position) ?? 0)
		if word_before != word_after { run(program, input, pc + 1, position, slots) } else { Err(NoMatch) }
	}
	Ok(Split(preferred, fallback)) => match run(program, input, preferred, position, slots) {
		Ok(found) => Ok(found)
		Err(NoMatch) => run(program, input, fallback, position, slots)
	}
	Ok(Jump(target)) => run(program, input, target, position, slots)
	Ok(Save(slot)) => run(program, input, pc + 1, position, slots.set(slot, At(position)) ?? slots)
	Ok(Accept) | Err(OutOfBounds) => Ok({ end: position, slots })
}

in_class : ByteClass, U8 -> Bool
in_class = |class, byte| class.ranges.any(|(low, high)| byte >= low and byte <= high) != class.negated

is_word_byte : U8 -> Bool
is_word_byte = |byte| Ascii.is_alphanumeric(byte) or byte == '_'

## Try to match with the match starting exactly at `start`.
match_at : Regex, List(U8), U64 -> Try(Regex.Match, [NoMatch])
match_at = |regex, input, start| {
	found = run(regex.program, input, 0, start, List.repeat(Unset, regex.group_count * 2))?
	slice = |from, to| Str.from_utf8_lossy(input.sublist({ start: from, len: to - from }))
	groups = found.slots.chunks_of(2).map(
		|bounds| match bounds {
			[At(from), At(to)] => Matched(slice(from, to))
			_ => Unmatched
		},
	)

	Ok({ start, end: found.end, text: slice(start, found.end), groups })
}

# Tests

## The matched texts for a pattern, so tests can compare plain lists.
texts : Str, Str -> Try(List(Str), [InvalidPattern(Str)])
texts = |pattern, text| {
	regex = Regex.compile(pattern)?
	Ok(Regex.find_all(regex, text).map(|found| found.text))
}

expect texts("\\d+", "abc 123 def 4567") == Ok(["123", "4567"])
expect texts("[a-c]+", "abcd cab") == Ok(["abc", "cab"])
expect texts("[^ ]+", "one two") == Ok(["one", "two"])
expect texts("colou?r", "color colour") == Ok(["color", "colour"])
expect texts("cat|dog", "hotdog cats") == Ok(["dog", "cat"])
expect texts("^\\w+$", "hello") == Ok(["hello"])
expect texts("\\bfoo\\b", "foo food foo") == Ok(["foo", "foo"])
expect texts("a{2,3}", "aaaa a aa") == Ok(["aaa", "aa"])
expect texts("<.+?>", "<a><b>") == Ok(["<a>", "<b>"])
expect texts("<.+>", "<a><b>") == Ok(["<a><b>"])
expect texts(".", "é!") == Ok(["é", "!"])
expect texts("x", "abc") == Ok([])
expect texts("(a", "a") == Err(InvalidPattern("missing ')'"))
expect texts("a)", "a") == Err(InvalidPattern("unmatched ')' at byte 1"))
expect texts("*a", "a") == Err(InvalidPattern("nothing to repeat at byte 0"))
expect texts("(a*)*", "a") == Err(InvalidPattern("cannot repeat an expression that may match nothing"))

expect {
	regex = Regex.compile("(\\w+)@(\\w+)\\.com|(none)")?

	Regex.find_all(regex, "mail bob@example.com now").map(|found| (found.start, found.end, found.groups))
		== [(5, 20, [Matched("bob"), Matched("example"), Unmatched])]
}
