import ../Cli/Clipboard as Clipboard
import ../Cli/Input as Input
import ../Lib/JsonValue as JsonValue

## `ms json`
JsonCmd :: [].{
	summary : Str
	summary = "Pretty print or minify JSON"

	usage : Str
	usage = "ms json <pretty|minify> [JSON]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		["pretty", .. as rest] => {
			text = Input.required_text!(rest, "No JSON provided")?
			document = JsonValue.parse(text)?
			Clipboard.copy_and_print_block!(document.to_pretty())
		}
		["minify", .. as rest] => {
			text = Input.required_text!(rest, "No JSON provided")?
			document = JsonValue.parse(text)?
			Clipboard.copy_and_print!(document.to_compact())
		}
		_ => Err(Usage(usage))
	}
}
