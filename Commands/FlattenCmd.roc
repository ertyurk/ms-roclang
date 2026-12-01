import pf.Stdout
import ../Cli/Input as Input

## `ms flatten`
FlattenCmd :: [].{
	summary : Str
	summary = "Remove newlines from text"

	usage : Str
	usage = "ms flatten [TEXT]"

	run! : List(Str) => Try({}, _)
	run! = |args| {
		text = Input.required_text!(args, "No text provided")?
		Stdout.line!(flatten(text))
	}

	## Join all lines into one, adding nothing where the newlines were.
	flatten : Str -> Str
	flatten = |text| text.replace_each("\n", "")
}

expect FlattenCmd.flatten("one\ntwo\nthree") == "onetwothree"
expect FlattenCmd.flatten("a \nb\n") == "a b"
expect FlattenCmd.flatten("no newlines") == "no newlines"
