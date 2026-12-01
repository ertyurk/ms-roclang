import pf.Stdout
import ../Cli/Input as Input
import ../Lib/Regex as Regex

## `ms regex`
RegexCmd :: [].{
	summary : Str
	summary = "Test regex pattern against text"

	usage : Str
	usage = "ms regex <PATTERN> [TEXT]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[pattern, .. as rest] => {
			text = Input.text!(rest)?
			found = report(pattern, text)?
			Stdout.line!(found)
		}
		[] => Err(Usage(usage))
	}

	## Every match with its byte positions, then the capture groups of the first match.
	report : Str, Str -> Try(Str, [InvalidPattern(Str)])
	report = |pattern, text| {
		regex = Regex.compile(pattern)?
		matches = Regex.find_all(regex, text)

		match matches {
			[] => Ok("No matches found")
			[first, ..] => {
				heading = "Found ${matches.len().to_str()} match(es):"
				match_lines = matches.map_with_index(
					|found, index| "  Match ${(index + 1).to_str()}: '${found.text}' at position ${found.start.to_str()}-${found.end.to_str()}",
				)

				Ok(Str.join_with(match_lines.prepend(heading).concat(group_lines(first)), "\n"))
			}
		}
	}
}

## The groups that took part in the match, numbered as in the pattern.
group_lines : Regex.Match -> List(Str)
group_lines = |found| {
	lines = found.groups
		.map_with_index(|group, index| (index + 1, group))
		.keep_oks(
			|(number, group)| match group {
				Matched(text) => Ok("  Group ${number.to_str()}: '${text}'")
				Unmatched => Err(Unmatched)
			},
		)

	if found.groups.is_empty() { [] } else { ["", "Capture groups:"].concat(lines) }
}

expect RegexCmd.report("\\d+", "a1 b22") == Ok("Found 2 match(es):\n  Match 1: '1' at position 1-2\n  Match 2: '22' at position 4-6")
expect RegexCmd.report("(\\w+)@(\\w+)", "me@host") == Ok("Found 1 match(es):\n  Match 1: 'me@host' at position 0-7\n\nCapture groups:\n  Group 1: 'me'\n  Group 2: 'host'")
expect RegexCmd.report("(a)|(b)", "b") == Ok("Found 1 match(es):\n  Match 1: 'b' at position 0-1\n\nCapture groups:\n  Group 2: 'b'")
expect RegexCmd.report("x", "abc") == Ok("No matches found")
expect RegexCmd.report("(", "abc").is_err()
