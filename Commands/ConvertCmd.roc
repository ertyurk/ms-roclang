import pf.Stdout
import ../Cli/Input as Input
import ../Lib/JsonValue as JsonValue
import ../Lib/Toml as Toml
import ../Lib/Yaml as Yaml

## `ms convert`
ConvertCmd :: [].{
	summary : Str
	summary = "Convert between JSON, YAML, and TOML"

	usage : Str
	usage = "ms convert <json|yaml|toml> [INPUT]"

	run! : List(Str) => Try({}, _)
	run! = |args| match args {
		[format, .. as rest] => {
			input = Input.required_text!(rest, "No input provided")?
			converted = convert(format, input)?
			Stdout.line!(converted)
		}
		[] => Err(Usage(usage))
	}

	## Detect the format of `input` and re-write it as `format`.
	convert : Str, Str -> Try(Str, [InvalidInput(Str), Failed(Str)])
	convert = |format, input| {
		document = detect(input.trim()) ? |_| InvalidInput("Could not detect input format. Supported: JSON, YAML, TOML")

		match format.with_ascii_lowercased() {
			"json" => Ok(document.to_pretty())
			"yaml" | "yml" => Ok(Yaml.to_str(document))
			"toml" => Toml.to_str(document).map_err(
				|problem| match problem {
					UnsupportedToml(reason) => Failed(reason)
				},
			)
			_ => Err(InvalidInput("Unsupported target format: ${format}. Use json, yaml, or toml"))
		}
	}
}

## Try the formats from strictest to most lenient: almost any text is valid YAML.
detect : Str -> Try(JsonValue, [UnknownFormat])
detect = |input|
	JsonValue.parse(input)
		.on_err(|_| Toml.parse(input))
		.on_err(|_| Yaml.parse(input))
		.map_err(|_| UnknownFormat)

expect ConvertCmd.convert("yaml", "{\"name\":\"ms\",\"tags\":[\"a\",\"b\"]}") == Ok("name: ms\ntags:\n- a\n- b")
expect ConvertCmd.convert("toml", "{\"name\":\"ms\",\"pkg\":{\"v\":1}}") == Ok("name = \"ms\"\n\n[pkg]\nv = 1")
expect ConvertCmd.convert("json", "name = \"ms\"\n[pkg]\nv = 1") == Ok("{\n  \"name\": \"ms\",\n  \"pkg\": {\n    \"v\": 1\n  }\n}")
expect ConvertCmd.convert("JSON", "name: ms\ntags:\n  - a") == Ok("{\n  \"name\": \"ms\",\n  \"tags\": [\n    \"a\"\n  ]\n}")
expect ConvertCmd.convert("toml", "[1, 2]") == Err(Failed("the top level of a TOML document must be a table"))
expect ConvertCmd.convert("xml", "{}") == Err(InvalidInput("Unsupported target format: xml. Use json, yaml, or toml"))
expect ConvertCmd.convert("json", "a: 1\n   b: 2") == Err(InvalidInput("Could not detect input format. Supported: JSON, YAML, TOML"))
