## ANSI terminal styling.
##
## Styles nest: `Style.bold(Style.blue("src"))`. Output is always styled,
## even when it is piped, because the platform cannot tell a terminal from a file.
Style :: [].{
	bold : Str -> Str
	bold = |text| paint("1", text)

	dim : Str -> Str
	dim = |text| paint("2", text)

	red : Str -> Str
	red = |text| paint("31", text)

	green : Str -> Str
	green = |text| paint("32", text)

	yellow : Str -> Str
	yellow = |text| paint("33", text)

	blue : Str -> Str
	blue = |text| paint("34", text)

	cyan : Str -> Str
	cyan = |text| paint("36", text)

	white : Str -> Str
	white = |text| paint("37", text)
}

## Wrap `text` in a Select Graphic Rendition sequence and reset afterwards.
paint : Str, Str -> Str
paint = |code, text| "\u(1b)[${code}m${text}\u(1b)[0m"

expect Style.red("x") == "\u(1b)[31mx\u(1b)[0m"
expect Style.bold(Style.blue("x")) == "\u(1b)[1m\u(1b)[34mx\u(1b)[0m\u(1b)[0m"
